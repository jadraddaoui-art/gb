# frozen_string_literal: true

module Security
  module ScanResultPolicies
    # Records automatic bypasses of approval policies for the latest merge request diff. The bypass
    # is recorded against that diff, so a later push by anyone else does not inherit it.
    # RecheckAutomaticBypassService decides which policies to bypass.
    class AutomaticBypassMergeRequestService
      include ::Gitlab::Utils::StrongMemoize

      # @param current_user [User] the merge request author, recorded as the user who bypassed
      # @param security_policies [Array<Security::Policy>] policies without a bypass for the latest diff
      def initialize(merge_request:, current_user:, security_policies:)
        @merge_request = merge_request
        @current_user = current_user
        @security_policies = security_policies
      end

      def execute
        return error('Automatic bypass is not available', :not_available) unless available?

        moved_policies = move_bypasses_to_latest_diff
        bypassed_policies = (security_policies - moved_policies).select { |policy| bypass_security_policy(policy) }

        if bypassed_policies.empty? && moved_policies.empty?
          return error('No security policies to bypass', :no_bypassable_policies)
        end

        trigger_merge_request_update_subscriptions

        ServiceResponse.success(payload: {
          merge_request: merge_request,
          security_policies: bypassed_policies,
          refreshed_security_policies: moved_policies
        })
      end

      private

      delegate :project, :merge_request_diff, to: :merge_request
      attr_reader :merge_request, :current_user, :security_policies

      def available?
        AutomaticMergeRequestBypass.enabled?(project)
      end

      # @note A bypass recorded for an older diff moves to the latest one. This is not audited,
      #   because the bypass itself did not change.
      def move_bypasses_to_latest_diff
        events = merge_request.approval_policy_merge_request_bypass_events.automatic
          .for_security_policies(security_policies.map(&:id)).to_a
          .reject { |event| event.applies_to?(merge_request) }
        return [] if events.empty?

        merge_request.approval_policy_merge_request_bypass_events.id_in(events.map(&:id))
          .update_all(merge_request_diff_id: merge_request_diff.id)

        moved_policy_ids = events.map(&:security_policy_id)
        security_policies.select { |policy| moved_policy_ids.include?(policy.id) }
      end

      def bypass_security_policy(security_policy)
        security_policy.create_merge_request_bypass_event!(
          project: project,
          user: current_user,
          reason: reason(security_policy),
          merge_request: merge_request,
          merge_request_diff: merge_request_diff
        )

        audit_bypass(security_policy)
        true
      rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
        # Another bypass was recorded for this policy concurrently.
        false
      end

      def audit_bypass(security_policy)
        checker = bot_checker(security_policy)
        auditor = PolicyBypassAuditor.new(
          security_policy: security_policy,
          project: project,
          user: current_user,
          branch_name: merge_request.target_branch,
          bypass_context: BypassContexts::AutomaticMergeRequestContext.new(
            merge_request: merge_request, reason: reason(security_policy)
          )
        )

        if checker.service_account_id.present?
          auditor.log_service_account_bypass(checker.service_account_id)
        else
          auditor.log_access_token_bypass(checker.access_token_ids)
        end
      end

      def bot_checker(security_policy)
        strong_memoize_with(:bot_checker, security_policy.id) do
          BotBypassChecker.new(bypass_settings: security_policy.bypass_settings, user: current_user)
        end
      end

      def reason(security_policy)
        message = if current_user.service_account?
                    s_('SecurityOrchestration|Automatically bypassed by service account %{username} in ' \
                      '%{project} according to security policy %{policy}')
                  else
                    s_('SecurityOrchestration|Automatically bypassed by access token %{username} in ' \
                      '%{project} according to security policy %{policy}')
                  end

        format(
          message, username: current_user.username, project: project.full_path, policy: security_policy.name
        ).truncate(1024)
      end

      def trigger_merge_request_update_subscriptions
        GraphqlTriggers.merge_request_approval_state_updated(merge_request)
        GraphqlTriggers.merge_request_merge_status_updated(merge_request)

        return unless merge_request.auto_merge_enabled?

        AutoMergeProcessWorker.perform_async({ 'merge_request_id' => merge_request.id })
      end

      def error(message, reason)
        ServiceResponse.error(message: message, reason: reason)
      end
    end
  end
end
