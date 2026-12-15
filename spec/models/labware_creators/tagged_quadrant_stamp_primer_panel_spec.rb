# frozen_string_literal: true

require 'spec_helper'

RSpec.describe LabwareCreators::TaggedQuadrantStampPrimerPanel do
  subject(:creator) { described_class.new(attributes) }

  let(:purpose_uuid) { 'aqc-pcr' }
  let(:tag_plate) { create(:plate, size: 384, barcode_number: '5') }
  let(:template_name) { 'AQC384' }
  let(:template) { create(:tag_layout_template, uuid: 'template', name: template_name) }
  let(:lot) { create(:lot, template:) }
  let(:qcable_state) { 'available' }
  let(:stock_plate) { create(:stock_plate_for_plate, barcode_number: '2') }
  let(:parent) { create(:plate, barcode_number: '3', stock_plate: stock_plate) }
  let(:second_parent) { create(:plate, barcode_number: '4', stock_plate: stock_plate) }
  let(:metadata) { instance_spy(LabwareMetadata) }
  let(:sources) { [parent, second_parent] }
  let(:attributes) do
    {
      parent_uuid: parent.uuid,
      purpose_uuid: purpose_uuid,
      user_uuid: 'user',
      tag_plate_barcode: tag_plate.barcode.machine,
      transfers: sources.zip(%w[A1 B1]).map do |source, location|
        {
          source_plate: source.uuid,
          source_asset: "#{source.uuid}-well",
          outer_request: "#{source.uuid}-request",
          new_target: { location: }
        }
      end
    }
  end

  before do
    create(:purpose_config, uuid: purpose_uuid, name: 'AQC PCR', tag_layout_templates: ['AQC384'])
    sources.each { |source| stub_plate(source, stub_search: false) }
    stub_plate(tag_plate, stub_search: false, custom_includes: 'wells.aliquots')
    stub_plate(tag_plate, stub_search: false, custom_query: [:plate_with_wells, tag_plate.uuid])
    stub_qcable(create(:qcable, state: qcable_state, labware: tag_plate, lot: lot))
    stub_post('TransferRequestCollection')
  end

  shared_examples 'converting the scanned plate' do
    let(:expected_transfers) do
      sources.zip(%w[A1 B1]).map do |source, location|
        {
          source_asset: "#{source.uuid}-well",
          outer_request: "#{source.uuid}-request",
          target_asset: tag_plate.wells.find { |well| well.location == location }.uuid
        }
      end
    end

    before do
      stub_post('PooledPlateCreation')
      stub_post('TagLayout')
      stub_post('StateChange')
      stub_post('PlateConversion', instance_double(Sequencescape::Api::V2::PlateConversion, target: tag_plate))
      allow(LabwareMetadata).to receive(:new).with(user_uuid: 'user', labware: tag_plate).and_return(metadata)
    end

    it 'uses the scanned plate as the child instead of creating one', :aggregate_failures do
      expect(creator.save).to be(true)
      expect(creator.redirection_target.uuid).to eq(tag_plate.uuid)
      expect(Sequencescape::Api::V2::PooledPlateCreation).not_to have_received(:create!)
    end

    it 'transfers, tags, exhausts and converts the scanned plate', :aggregate_failures do
      creator.save!
      expect(Sequencescape::Api::V2::TransferRequestCollection).to have_received(:create!).with(
        transfer_requests_attributes: expected_transfers, user_uuid: 'user'
      ).ordered
      expect(Sequencescape::Api::V2::TagLayout).to have_received(:create!).with(
        plate_uuid: tag_plate.uuid, tag_layout_template_uuid: template.uuid, user_uuid: 'user',
        enforce_uniqueness: false
      ).ordered
      expect(Sequencescape::Api::V2::StateChange).to have_received(:create!).with(
        hash_including(target_uuid: tag_plate.uuid, target_state: 'exhausted')
      ).ordered
      expect(Sequencescape::Api::V2::PlateConversion).to have_received(:create!).with(
        parent_uuid: parent.uuid, additional_parent_uuids: sources.drop(1).map(&:uuid),
        target_uuid: tag_plate.uuid, purpose_uuid: purpose_uuid, user_uuid: 'user'
      ).ordered
    end

    it 'keeps the stock barcode for each contributing quadrant' do
      expected_metadata = sources.each_index.to_h { |index| [:"stock_barcode_q#{index}", stock_plate.barcode.human] }
      creator.save!
      expect(metadata).to have_received(:update!).with(expected_metadata)
    end
  end

  it_behaves_like 'converting the scanned plate'

  context 'with only one source' do
    let(:sources) { [parent] }

    it_behaves_like 'converting the scanned plate'
  end

  shared_examples 'an invalid tag plate' do |message|
    it 'rejects the submission before transferring', :aggregate_failures do
      expect(creator.save).to be(false)
      expect(creator.errors[:tag_plate_barcode]).to include(message)
      expect(Sequencescape::Api::V2::TransferRequestCollection).not_to have_received(:create!)
    end
  end

  context 'when the tag plate is exhausted' do
    let(:qcable_state) { 'exhausted' }

    it_behaves_like 'an invalid tag plate', 'is not available'
  end

  context 'when the template is not approved' do
    let(:template_name) { 'Other' }

    it_behaves_like 'an invalid tag plate', 'uses a template that is not approved for this purpose'
  end

  context 'when the tag plate already contains material' do
    let(:tag_plate) { create(:plate, size: 384, barcode_number: '5', aliquots_without_requests: 1, well_count: 2) }

    it_behaves_like 'an invalid tag plate', 'is not an unused 384-well tag plate'
  end

  context 'when a submission pool on the second source requires dual indexing' do
    let(:second_parent) { create(:plate, submission_pools_count: 1, plates_in_submission: 2) }

    before do
      query = instance_double(JsonApiClient::Query::Builder, find: [template])
      allow(Sequencescape::Api::V2::TagLayoutTemplate).to receive(:includes).with(:tag2_group).and_return(query)
    end

    it_behaves_like 'an invalid tag plate', 'must use a dual-index template'
  end
end
