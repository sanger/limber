# frozen_string_literal: true

module Presenters
  # Collects fields for AmpSeqQC submission.
  class SubmissionPlatePresenterForAmpSeqQC < SubmissionPlatePresenter
    def collect_project?
      true
    end

    def collect_primer_panel?
      true
    end

    def default_primer_panel_name
      purpose_config.dig(:submission_options_common, :default_primer_panel_name)
    end

    def primer_panel_names
      @primer_panel_names ||=
        Sequencescape::Api::V2.merge_page_results(Sequencescape::Api::V2::PrimerPanel.where({})).map(&:name)
    end
  end
end
