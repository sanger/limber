# frozen_string_literal: true

require 'rails_helper'

RSpec.feature 'Creating a tagged quadrant stamp primer panel plate', :js do
  let(:user) { create(:user) }
  let(:parent_plate) do
    create(:plate, purpose_uuid: 'aqc-norm', purpose_name: 'AQC Norm', state: 'passed', well_count: 0)
  end
  let(:tag_plate) { create(:plate, purpose_uuid: 'aqc-pcr', purpose_name: 'AQC PCR', size: 384, well_count: 1) }
  let(:template) { create(:tag_layout_template, name: 'AQC384') }
  let(:lot) { create(:lot, template:) }
  let(:qcable) { create(:qcable, labware: tag_plate, lot: lot) }

  around do |example|
    original_setting = ApplicationController.allow_forgery_protection
    ApplicationController.allow_forgery_protection = true
    example.run
  ensure
    ApplicationController.allow_forgery_protection = original_setting
  end

  background do
    create(:purpose_config, uuid: 'aqc-norm', name: 'AQC Norm')
    create(
      :purpose_config,
      uuid: 'aqc-pcr',
      name: 'AQC PCR',
      creator_class: 'LabwareCreators::TaggedQuadrantStampPrimerPanel',
      tag_layout_templates: ['AQC384']
    )
    create(:pipeline, relationships: { 'AQC Norm' => 'AQC PCR' })
    stub_swipecard_search('abcdef', user)
    stub_barcode_printers(create_list(:plate_barcode_printer, 3))
    stub_plate(parent_plate)
    stub_plate(parent_plate, stub_search: false, custom_includes: 'wells.aliquots.request.poly_metadata')
    stub_plate(tag_plate, stub_search: false, custom_includes: 'wells.aliquots')
    stub_qcable(qcable)
    stub_request(:get, %r{http://example\.com:3000/api/v2/labware\?.*include=qc_files}).to_return(
      headers: { 'Content-Type' => 'application/vnd.api+json' },
      body: { data: [{ id: parent_plate.id.to_s, type: 'plates', relationships: { qc_files: { data: [] } } }] }.to_json
    )
    stub_request(:get, %r{http://example\.com:3000/api/v2/labware/\d+/comments\?include=user}).to_return(
      headers: { 'Content-Type' => 'application/vnd.api+json' }, body: { data: [] }.to_json
    )
    metadata_url = %r{http://example\.com:3000/api/v2/labware/\d+\?include=custom_metadatum_collection}
    stub_request(:get, metadata_url).to_return do |request|
      {
        headers: { 'Content-Type' => 'application/vnd.api+json' },
        body: { data: { id: request.uri.path.split('/').last, type: 'labware' } }.to_json
      }
    end
  end

  scenario 'shows all four source slots and creates only after both scans are ready', :aggregate_failures do
    fill_in_swipecard_and_barcode('abcdef', parent_plate.barcode.machine)
    click_on('Add an empty AQC PCR plate')

    (1..4).each { |slot| expect(page).to have_field("Plate #{slot}") }
    expect(page).to have_button('Create', disabled: true)
    stub_source_scan
    scan_in('Plate 1', with: parent_plate.barcode.machine)
    choose('Panel 1')
    expect(page).to have_button('Create', disabled: true)
    scan_in('Tag plate barcode', with: tag_plate.barcode.machine, terminate: :enter)
    expect(page).to have_text(lot.lot_number)
    expect(page).to have_text('AQC384')
    stub_tagged_creation
    click_on('Create')
    expect(page).to have_current_path(plate_path(tag_plate))
    expect(page).to have_css('#plate-title', text: 'AQC PCR')
  end

  def stub_source_scan
    stub_request(:get, %r{http://example\.com:3000/api/v2/plates\?.*filter%5Bbarcode%5D=}).to_return(
      headers: { 'Content-Type' => 'application/vnd.api+json' },
      body: { data: [source_scan_plate], included: source_scan_relationships }.to_json
    )
  end

  def source_scan_plate
    {
      id: parent_plate.id.to_s,
      type: 'plates',
      attributes: {
        uuid: parent_plate.uuid,
        labware_barcode: { machine: parent_plate.barcode.machine, human: parent_plate.barcode.human },
        number_of_columns: 12,
        number_of_rows: 8
      },
      relationships: { wells: { data: [{ type: 'wells', id: '1' }] } }
    }
  end

  def source_scan_relationships
    [
      {
        type: 'wells', id: '1', attributes: { position: { name: 'A1' }, uuid: 'source-well' },
        relationships: { requests_as_source: { data: [{ type: 'requests', id: '1' }] }, aliquots: { data: [] } }
      },
      {
        type: 'requests', id: '1', attributes: { uuid: 'request', state: 'started', library_type: 'AmpSeqQC' },
        relationships: { primer_panel: { data: { type: 'primer_panels', id: '1' } } }
      },
      { type: 'primer_panels', id: '1', attributes: { name: 'Panel 1' } }
    ]
  end

  def stub_tagged_creation
    stub_plate(tag_plate)
    stub_plate(tag_plate, stub_search: false, custom_includes: 'wells.aliquots.request.poly_metadata')
    stub_plate(tag_plate, stub_search: false, custom_query: [:plate_with_wells, tag_plate.uuid])
    stub_user(user)
    stub_post('TransferRequestCollection')
    stub_post('TagLayout')
    stub_post('StateChange')
    stub_post('CustomMetadatumCollection')
    stub_post('PlateConversion', instance_double(Sequencescape::Api::V2::PlateConversion, target: tag_plate))
  end
end
