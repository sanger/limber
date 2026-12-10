# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Presenters::SubmissionPlatePresenterForAmpSeqQC do
  subject(:presenter) { described_class.new(labware:) }

  let(:labware) { create(:plate_for_submission) }
  let(:first_panel) { Sequencescape::Api::V2::PrimerPanel.new(name: 'LGC_geno96') }
  let(:second_panel) { Sequencescape::Api::V2::PrimerPanel.new(name: 'Another panel') }
  let(:pages) { instance_double(Sequencescape::Api::V2::Base::SequencescapePaginator, total_pages: 2) }
  # JsonApiClient::Query::Builder delegates pages dynamically.
  let(:query) { double('primer panel query', pages: pages, to_a: [first_panel]) } # rubocop:disable RSpec/VerifiedDoubles
  let(:second_page) { instance_double(JsonApiClient::Query::Builder, to_a: [second_panel]) }

  before do
    create(:purpose_config, uuid: labware.purpose.uuid)
    allow(Sequencescape::Api::V2::PrimerPanel).to receive(:where).with({}).and_return(query)
    allow(query).to receive(:page).with(2).and_return(second_page)
  end

  it 'loads panel names from all API pages' do
    expect(presenter.primer_panel_names).to contain_exactly('LGC_geno96', 'Another panel')
  end

  it 'loads panel names once per presenter' do
    2.times { presenter.primer_panel_names }
    expect(Sequencescape::Api::V2::PrimerPanel).to have_received(:where).with({}).once
  end

  it 'propagates API errors' do
    error = JsonApiClient::Errors::ConnectionError.new(nil, 'API unavailable')
    allow(Sequencescape::Api::V2::PrimerPanel).to receive(:where).and_raise(error)
    expect { presenter.primer_panel_names }.to raise_error(JsonApiClient::Errors::ConnectionError)
  end
end
