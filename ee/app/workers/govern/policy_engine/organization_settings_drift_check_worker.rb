# frozen_string_literal: true

module Govern
  module PolicyEngine
    class OrganizationSettingsDriftCheckWorker
      include ApplicationWorker

      idempotent!
      deduplicate :until_executed, if_deduplicated: :reschedule_once
      data_consistency :sticky
      feature_category :security_policy_management
      urgency :low
      defer_on_database_health_signal :gitlab_sec, [:govern_policies], 1.minute

      FULL_RUN_LEASE_KEY = 'govern:policy_engine:settings_drift_check:full_run:%d'
      FULL_RUN_LEASE_TIMEOUT = 1.hour

      # @note The daily sweep holds this from enqueueing the full run until that run
      #   starts, so a targeted run in between can leave its policy to the full run.
      # @param organization_id [Integer]
      # @return [Gitlab::ExclusiveLease]
      def self.full_run_lease(organization_id)
        ::Gitlab::ExclusiveLease.new(format(FULL_RUN_LEASE_KEY, organization_id), timeout: FULL_RUN_LEASE_TIMEOUT)
      end

      def perform(organization_id, govern_policy_id = nil)
        # Release the sweep's lease first, so an early return below doesn't leave it held.
        release_full_run_lease(organization_id) unless govern_policy_id

        organization = ::Organizations::Organization.find_by_id(organization_id)
        return unless organization&.policy_store_experiment_available?
        return unless Feature.enabled?(:policy_store_settings_drift_check, organization)
        return if govern_policy_id && self.class.full_run_lease(organization_id).exists?

        OrganizationSettingsDriftCheckService.new(
          organization: organization, govern_policy_id: govern_policy_id
        ).execute
      end

      private

      # @note Released before the policies are read, so a policy changed during the
      #   full run still gets its own targeted run.
      # @param organization_id [Integer]
      # @return [void]
      def release_full_run_lease(organization_id)
        key = format(FULL_RUN_LEASE_KEY, organization_id)

        ::Gitlab::ExclusiveLease.cancel(key, ::Gitlab::ExclusiveLease.get_uuid(key))
      end
    end
  end
end
