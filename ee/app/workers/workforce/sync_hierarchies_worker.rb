# frozen_string_literal: true

module Workforce
  class SyncHierarchiesWorker
    include ApplicationWorker

    data_consistency :sticky
    feature_category :value_stream_management
    # :throttled, not :low: concurrency_limit buffering counts toward :low's queueing target.
    urgency :throttled
    idempotent!
    # Manual and activation syncs: one per tenant queued or running, and a trigger during one runs it once more
    # after. Scheduled syncs aren't deduplicated, so a manual sync never waits for the tenant's daily slot.
    deduplicate :until_executed, if_deduplicated: :reschedule_once
    worker_has_external_dependencies!
    concurrency_limit -> { 10 }
    defer_on_database_health_signal :gitlab_main_org, %i[workforce_hierarchies workforce_people], 1.minute

    # @param integration_id [Integer] id of the Integrations::Workday
    def perform(integration_id)
      integration = Integrations::Workday.find_by_id(integration_id)
      return unless integration

      result = Workforce::Sync::TenantSyncService.new(integration).execute

      if result.success?
        log_extra_metadata_on_done(:workforce_hierarchy_id, result.payload[:hierarchy].id)
      else
        log_extra_metadata_on_done(:skipped, result.reason)
      end
    end
  end
end
