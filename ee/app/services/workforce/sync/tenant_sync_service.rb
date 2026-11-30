# frozen_string_literal: true

module Workforce
  module Sync
    # Runs one sync of a tenant's workforce hierarchy from its Workday integration, scheduled or manual.
    class TenantSyncService
      # @param integration [Integrations::Workday]
      def initialize(integration)
        @integration = integration
      end

      # @return [ServiceResponse] a success with the hierarchy, or an error with `reason` `:unavailable`
      def execute
        unless available?
          return ServiceResponse.error(message: 'The Workday integration is not available.', reason: :unavailable)
        end

        hierarchy = Workforce::Hierarchy.find_or_create_for_integration!(integration)

        ServiceResponse.success(payload: { hierarchy: hierarchy })
      end

      private

      attr_reader :integration

      def available?
        integration.activated? && group.present? && Integrations::Workday.available_for_group?(group)
      end

      def group
        integration.group
      end
    end
  end
end
