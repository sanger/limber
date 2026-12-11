# frozen_string_literal: true

module LabwareCreators
  # Quad Stamps scanned source plates into an existing tag plate.
  class TaggedQuadrantStampPrimerPanel < QuadrantStampPrimerPanel
    include TaggedPlateBehaviour

    self.page = 'tagged_quadrant_stamp_primer_panel'
    self.attributes += [:tag_plate_barcode]

    attr_accessor :tag_plate_barcode

    validates :tag_plate_barcode, presence: true
    validate :validate_tag_plate, if: -> { tag_plate_barcode.present? && transfers.present? }

    def scan_tag_plate
      qcable = find_tag_plate
      problem = tag_plate_problem(qcable)
      return { error: problem } if problem

      { qcable: Presenters::QcablePresenter.new(qcable) }
    end

    private

    def enforce_same_template_within_pool?
      purpose_config.fetch(:enforce_same_template_within_pool, false)
    end

    def requires_tag2?
      cross_plate_pool_detection? && source_pools.any? { |pool| pool.plates_in_submission > 1 }
    end

    def create_labware!
      transfer_material_from_parent!(tag_plate.asset_uuid)
      apply_tag_layout!
      flag_tag_plate_as_exhausted
      @child = convert_tag_plate!.target
      LabwareMetadata.new(user_uuid: user_uuid, labware: child).update!(stock_barcodes_by_quadrant)
      true
    end

    def apply_tag_layout!
      Sequencescape::Api::V2::TagLayout.create!(
        plate_uuid: tag_plate.asset_uuid,
        tag_layout_template_uuid: tag_plate.template_uuid,
        enforce_uniqueness: requires_tag2?,
        user_uuid: user_uuid
      )
    end

    def convert_tag_plate!
      Sequencescape::Api::V2::PlateConversion.create!(
        parent_uuid: parent_uuids.first,
        additional_parent_uuids: parent_uuids.drop(1),
        purpose_uuid: purpose_uuid,
        target_uuid: tag_plate.asset_uuid,
        user_uuid: user_uuid
      )
    end

    TagPlate = Struct.new(:asset_uuid, :template_uuid)
    private_constant :TagPlate

    attr_reader :tag_plate

    def validate_tag_plate
      @tag_plate = nil
      qcable = find_tag_plate
      problem = tag_plate_problem(qcable)
      return errors.add(:tag_plate_barcode, problem) if problem

      @tag_plate = TagPlate.new(qcable.labware.uuid, qcable.lot.template.uuid)
    end

    def find_tag_plate
      return if tag_plate_barcode.blank?

      Sequencescape::Api::V2::Qcable
        .includes(:labware, lot: [{ lot_type: :target_purpose }, :template])
        .find(barcode: tag_plate_barcode.strip)
        .first
    end

    def tag_plate_problem(qcable)
      return 'was not found' unless qcable
      return 'is not available' unless qcable.state == 'available'
      return 'is not an unused 384-well tag plate' unless unused_destination?(qcable.labware.uuid)

      template = qcable.lot.template
      unless Array(purpose_config[:tag_layout_templates]).include?(template.name)
        return 'uses a template that is not approved for this purpose'
      end

      template_problem(template.uuid)
    end

    def unused_destination?(uuid)
      plate = Sequencescape::Api::V2.plate_with_custom_includes('wells.aliquots', uuid:)
      plate&.size == target_rows * target_columns && plate.wells.none? { |well| well.aliquots.present? }
    end

    def template_problem(uuid)
      if requires_tag2?
        problem = dual_index_template_problem(uuid)
        return problem if problem
      end

      if enforce_same_template_within_pool? && used_template_uuids.present? && used_template_uuids.exclude?(uuid)
        'uses a different template from the submission pool'
      end
    end

    def dual_index_template_problem(uuid)
      template = Sequencescape::Api::V2::TagLayoutTemplate.includes(:tag2_group).find(uuid:).first
      return 'must use a dual-index template' unless template&.dual_index?
      return unless used_template_uuids.include?(uuid)

      'uses a template that has already been used in a submission pool'
    end

    def source_pools
      @source_pools ||= Array(transfers).pluck(:source_plate).uniq.flat_map do |uuid|
        Sequencescape::Api::V2::Plate.find_by(uuid:)&.submission_pools || []
      end
    end

    def used_template_uuids
      @used_template_uuids ||= source_pools.flat_map { |pool| pool.tag_layout_templates.map(&:uuid) }
    end
  end
end
