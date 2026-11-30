# frozen_string_literal: true

module Security
  module ScanResultPolicies
    # Decides which approval policies of a merge request stay bypassed automatically for its
    # latest diff. Recording and reverting the bypasses is left to the two bypass services.
    class RecheckAutomaticBypassService
      include ::Gitlab::Utils::StrongMemoize

      def initialize(merge_request:)
        @merge_request = merge_request
      end

      def execute
        return error('Automatic bypass is not available', :not_available) unless available?
        return error('Merge request is not open', :not_open) unless merge_request.open?

        if commits_by_author?
          revert(bypassed_policy_ids - allowed_policies.map(&:id))
          bypass(pending_policies)
        else
          revert(bypassed_policy_ids)
        end

        ServiceResponse.success
      end

      private

      attr_reader :merge_request

      delegate :project, :author, :merge_request_diff, to: :merge_request

      def available?
        AutomaticMergeRequestBypass.enabled?(project)
      end

      # @note A bypass for the latest diff was checked against the same commits, so the commits
      #   are only loaded when a policy still has to be bypassed for that diff.
      def commits_by_author?
        pending_policies.empty? || commits_checker.signed_by_user?
      end

      # @return [Array<Security::Policy>] policies whose bypass_settings list the author and that
      #   were not bypassed manually
      def allowed_policies
        return [] unless merge_request_diff&.persisted? && AutomaticMergeRequestBypass.eligible_author?(author)

        merge_request.security_policies_with_bypass_settings.select do |policy|
          manually_bypassed_policy_ids.exclude?(policy.id) &&
            BotBypassChecker.new(bypass_settings: policy.bypass_settings, user: author).bypass_allowed?
        end
      end
      strong_memoize_attr :allowed_policies

      # @return [Array<Security::Policy>] allowed policies without an automatic bypass for the latest diff
      def pending_policies
        current_policy_ids = automatic_bypass_events
          .select { |event| event.applies_to?(merge_request) }
          .map(&:security_policy_id)

        allowed_policies.reject { |policy| current_policy_ids.include?(policy.id) }
      end
      strong_memoize_attr :pending_policies

      def bypass_events
        merge_request.approval_policy_merge_request_bypass_events.to_a
      end
      strong_memoize_attr :bypass_events

      def automatic_bypass_events
        bypass_events.select(&:automatic?)
      end

      def bypassed_policy_ids
        automatic_bypass_events.map(&:security_policy_id)
      end

      def manually_bypassed_policy_ids
        bypass_events.reject(&:automatic?).map(&:security_policy_id)
      end

      def commits_checker
        AutomaticBypassCommitsChecker.new(merge_request: merge_request, user: author)
      end
      strong_memoize_attr :commits_checker

      def bypass(security_policies)
        return if security_policies.empty?

        AutomaticBypassMergeRequestService.new(
          merge_request: merge_request, current_user: author, security_policies: security_policies
        ).execute
      end

      def revert(security_policy_ids)
        return if security_policy_ids.empty?

        RevertAutomaticBypassMergeRequestService.new(
          merge_request: merge_request, current_user: author, security_policy_ids: security_policy_ids
        ).execute
      end

      def error(message, reason)
        ServiceResponse.error(message: message, reason: reason)
      end
    end
  end
end
