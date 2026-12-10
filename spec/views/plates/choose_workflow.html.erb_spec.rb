# frozen_string_literal: true

require 'rails_helper'

# rubocop:disable RSpec/DescribeClass, RSpec/MultipleExpectations, RSpec/ExampleLength
RSpec.describe 'plates/_choose_workflow.html.erb' do
  let(:labware) { create(:plate_for_submission) }
  let(:presenter_class) { Presenters::SubmissionPlatePresenterForAmpSeqQC }
  let(:presenter) { presenter_class.new(labware:) }
  let(:panel_field) { 'sequencescape_submission[request_options][primer_panel_name]' }
  let(:common_options) { { 'default_primer_panel_name' => 'Another panel' } }
  let(:submission_options) do
    {
      'Workflow 1' => {
        template_name: 'example',
        request_options: { primer_panel_name: 'LGC_geno96', read_length: 150 },
        autodetect_studies: true,
        autodetect_projects: false
      },
      'Workflow 2' => {
        template_name: 'example', request_options: { primer_panel_name: 'Another panel', read_length: 150 }
      },
      'Workflow 3' => {
        template_name: 'example', request_options: { primer_panel_name: 'LGC_geno96', read_length: 150 }
      }
    }
  end

  before do
    create(
      :purpose_config,
      uuid: labware.purpose.uuid,
      submission_options: submission_options,
      submission_options_common: common_options
    )
    Settings.submission_templates = { 'example' => SecureRandom.uuid }
    allow(view).to receive(:vite_javascript_tag).and_return('')
  end

  def render_workflows
    render partial: 'plates/choose_workflow', locals: { presenter: }
    Capybara.string(rendered)
  end

  context 'with the primer panel presenter' do
    before { allow(presenter).to receive(:primer_panel_names).and_return(%w[LGC_geno96] + ['Another panel']) }

    it 'renders the configured autodetection flags for each workflow in its asset groups' do
      configured_form, default_form = render_workflows.all('#submission_forms form')
      field_prefix = 'sequencescape_submission[asset_groups][0]'

      expect(configured_form).to have_field("#{field_prefix}[autodetect_studies]", type: 'hidden', with: 'true')
      expect(configured_form).to have_field("#{field_prefix}[autodetect_projects]", type: 'hidden', with: 'false')
      expect(default_form).to have_field("#{field_prefix}[autodetect_projects]", type: 'hidden', with: 'true')
    end

    it 'renders a shared Project ID field and project inputs for each workflow' do
      page = render_workflows

      expect(page).to have_field('Project ID', count: 1)
      expect(page.all('#submission_forms form')).to all(
        have_field('submission[project_cost_code]', type: 'hidden').and(
          have_field('sequencescape_submission[supplied_project_uuid]', type: 'hidden')
        )
      )
    end

    it 'renders one shared selector with the common default and one hidden field per workflow' do
      page = render_workflows
      expect(page).to have_select(
        'Primer panel',
        count: 1,
        selected: 'Another panel',
        options: ['Choose a primer panel', 'LGC_geno96', 'Another panel']
      )

      forms = page.all('#submission_forms form', count: 3)
      expect(forms).to all(have_no_select('Primer panel'))
      expect(forms).to all(have_field(panel_field, type: 'hidden', count: 1))
      expect(forms).to all(
        have_field('sequencescape_submission[request_options][read_length]', type: 'hidden', with: '150')
      )
    end

    it 'asks the user to choose if the common default is unavailable' do
      allow(presenter).to receive(:primer_panel_names).and_return(['LGC_geno96'])
      page = render_workflows

      expect(page).to have_select('Primer panel', selected: 'Choose a primer panel', disabled: false)
      expect(page).to have_button('Workflow 1', disabled: false)
    end

    context 'without common submission options' do
      let(:common_options) { nil }

      it 'asks the user to choose instead of using a workflow-specific default' do
        expect(render_workflows).to have_select('Primer panel', selected: 'Choose a primer panel', disabled: false)
      end
    end

    it 'explains why submission is disabled if no panels are available' do
      allow(presenter).to receive(:primer_panel_names).and_return([])
      page = render_workflows

      expect(page).to have_text('No primer panels are available')
      expect(page).to have_select('Primer panel', disabled: true)
      expect(page).to have_button('Workflow 1', disabled: true)
    end
  end

  context 'with the existing submission presenter' do
    let(:presenter_class) { Presenters::SubmissionPlatePresenter }

    it 'keeps the primer panel as a hidden request option' do
      forms = render_workflows.all('#submission_forms form')
      expect(forms.size).to eq(3)
      expect(forms).to all(have_no_css("select[name='#{panel_field}']"))
      expect(forms).to all(have_css("input[type='hidden'][name='#{panel_field}']", visible: :all))
    end
  end

  context 'with configured flowcell types' do
    let(:common_options) { super().merge('flowcell_types' => %w[LO MO HO]) }
    let(:submission_options) do
      super().tap { |options| options['Workflow 1'][:request_options][:requested_flowcell_type] = 'LO' }
    end

    before { allow(presenter).to receive(:primer_panel_names).and_return(['Another panel']) }

    it 'renders one required shared selector and a single hidden value in each form' do
      page = render_workflows
      expect(page).to have_select(
        'Flowcell type', count: 1, selected: 'Choose a flowcell type',
                         options: ['Choose a flowcell type', 'LO', 'MO', 'HO']
      )
      expect(page.find_by_id('requested_flowcell_type_global')[:required]).to be_truthy
      expect(page.all('#submission_forms form')).to all(
        have_field('sequencescape_submission[request_options][requested_flowcell_type]', type: 'hidden', count: 1)
      )
    end
  end

  it 'does not collect a flowcell type when none are configured' do
    allow(presenter).to receive(:primer_panel_names).and_return(['Another panel'])
    expect(render_workflows).to have_no_select('Flowcell type')
  end

  it 'keeps the primer panel hidden when the presenter flag is off' do
    allow(presenter).to receive(:collect_primer_panel?).and_return(false)

    form = render_workflows.first('#submission_forms form')
    expect(form).to have_no_select('Primer panel')
    expect(form).to have_css("input[type='hidden'][name='#{panel_field}']", visible: :all)
    expect(form).to have_button('Workflow 1', disabled: false)
  end
  # rubocop:enable RSpec/DescribeClass, RSpec/MultipleExpectations, RSpec/ExampleLength
end
