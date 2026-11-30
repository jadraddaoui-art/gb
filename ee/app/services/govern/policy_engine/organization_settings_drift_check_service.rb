# frozen_string_literal: true

module Govern
  module PolicyEngine
    class OrganizationSettingsDriftCheckService
      # With govern_policy_id the run covers that one policy's scope, right
      # after it was created or changed. The daily sweep passes nil and covers
      # every drift-check policy of the organization.
      def initialize(organization:, govern_policy_id: nil)
        @organization = organization
        @govern_policy_id = govern_policy_id
      end

      # TODO: resolve the projects the organization's drift-check policies
      # cover and enqueue their evaluation.
      # https://gitlab.com/gitlab-org/gitlab/-/work_items/630154
      def execute
        ServiceResponse.success
      end

      private

      attr_reader :organization, :govern_policy_id
    end
  end
end
