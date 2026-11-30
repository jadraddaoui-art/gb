# frozen_string_literal: true

module Gitlab
  module Duo
    module CodeReview
      extend Availability

      LITE_LEVEL = 'lite'
      STANDARD_LEVEL = 'standard'
      LEVELS = [LITE_LEVEL, STANDARD_LEVEL].freeze
      LEVELS_BY_FLOW_ID = { 'code_review' => :lite, 'standard_code_review' => :standard }.freeze
      LEVEL_VALUES = { LITE_LEVEL => 0, STANDARD_LEVEL => 1 }.freeze

      module_function

      def enabled?(user:, container:)
        ModeResolver.new(user: user, container: container).enabled?
      end

      def mode(user:, container:)
        ModeResolver.new(user: user, container: container).mode
      end

      def dap?(user:, container:)
        mode(user:, container:) == :dap
      end

      # The flag is the kill switch; the root group's beta setting and the project's
      # cascading setting decide where Standard reviews are available.
      def standard_available?(project:)
        return false unless project
        return false unless ::Feature.enabled?(:duo_code_review_standard_flow, project.root_ancestor)
        return false unless project.root_ancestor.duo_beta_flows_enabled?

        !!project.duo_code_review_depth_allowed
      end

      # The level of the code review flow that actually ran, as recorded by DWS.
      def level_for(workflow)
        return if workflow.flow_metadata_json.blank?

        metadata = ::Gitlab::Json.safe_parse(workflow.flow_metadata_json)
        LEVELS_BY_FLOW_ID[metadata['flow_id']] if metadata.is_a?(Hash)
      end
    end
  end
end
