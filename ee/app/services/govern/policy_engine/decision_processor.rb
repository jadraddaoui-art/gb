# frozen_string_literal: true

module Govern
  module PolicyEngine
    class DecisionProcessor
      include Gitlab::Utils::StrongMemoize

      STORED_ACTION_TYPE_KEY = 'type'

      def initialize(subject:, actor:, trigger:, dispatch_if: nil)
        @subject = subject
        @actor = actor
        @trigger = trigger
        @dispatch_if = dispatch_if
      end

      def process(response)
        decisions = response[:decisions]
        policies = policies_for(decisions)
        evaluated_at = Time.current
        conflicted = conflicted_settings(decisions, policies)

        decisions.each do |decision|
          policy = policies[decision[:policy_id]]
          next log(event: 'govern_unknown_policy', policy_id: decision[:policy_id]) unless policy

          act_on(decision, policy, conflicted, evaluated_at)
        end

        EvaluateService::Result.new(
          verdict: verdict(response), decisions: decisions, identifier: response[:identifier], policies: policies
        )
      end

      private

      attr_reader :subject, :actor, :trigger, :dispatch_if

      # Dispatch runs first and outside the transaction: it writes audit events
      # on main and enqueues their streaming, which a Sec transaction neither
      # covers nor should hold open.
      def act_on(decision, policy, conflicted, evaluated_at)
        dispatchable = dispatchable?(decision, policy)
        outcomes = dispatchable ? dispatch_actions(decision, policy, conflicted) : []

        ::SecApplicationRecord.transaction do
          record_evaluation(decision, policy, evaluated_at)
          # Enforcement rows track stored state, which a proposed write is not.
          # A decision outside dispatch_if ran no actions, so its row keeps the last real outcome.
          track_enforcement(decision, policy, evaluated_at, outcomes) if dispatchable && !gate_trigger?
        end
      end

      def dispatchable?(decision, policy)
        dispatch_if.nil? || dispatch_if.call(decision, policy)
      end

      def policies_for(decisions)
        # rubocop:disable Rails/Pluck -- plain array of hashes, not a relation
        Govern::Policy.for_organization(organization_id)
          .id_in(decisions.map { |decision| decision[:policy_id] }).index_by(&:id)
        # rubocop:enable Rails/Pluck
      end

      # An undecided policy is never allow, and any gating action denies.
      # GLAZ stamps gating from the policy's enforcement mode, so an audit or
      # warn match reports its actions non-gating and never denies here.
      def verdict(response)
        return :undecidable if response[:undecided_policy_ids].any?
        return :deny if response[:decisions].any? { |d| d[:actions].any? { |a| a[:gating] } }

        :allow
      end

      def record_evaluation(decision, policy, evaluated_at)
        # TODO: record an undecided policy as undecidable once the evaluation
        # verdict enum has that value. Deny is the fail-closed stand-in.
        # https://gitlab.com/gitlab-org/gitlab/-/work_items/634766
        violated = decision[:error] || decision[:matched]

        Gitlab::PolicyStore.record_evaluation(
          organization_id: organization_id,
          policy_id: policy.id,
          policy_version: policy.version,
          trigger_type: trigger,
          mode: policy.mode,
          verdict: violated ? 'deny' : 'allow',
          evaluated_at: evaluated_at,
          project_id: subject.id,
          user_id: actor.id,
          violations: violations_for(decision)
        )
      end

      def violations_for(decision)
        ViolationDetails.from_decision(decision).to_a.map { |detail| { 'details' => detail } }
      end

      # Settings that two enforce policies demand different values for. A gate evaluation
      # writes nothing back, so it has no conflict to report. Checked per evaluation, because
      # policies that did not overlap when saved can overlap later.
      def conflicted_settings(decisions, policies)
        return {} if gate_trigger?

        conflicted = demanded_settings(decisions, policies).select do |_setting, by_policy|
          values = by_policy.values
          values.any? { |value| value != values.first }
        end
        log_conflicts(conflicted) if conflicted.any?

        conflicted
      end

      # The demand is what the policy's rules constrain, so an unmatched (compliant) or errored
      # decision still holds it. A fired target comes last, so it wins as the value the executor
      # writes. A target without an expected value demands nothing, as the executor never writes it.
      def demanded_settings(decisions, policies)
        decisions.each_with_object(Hash.new { |hash, key| hash[key] = {} }) do |decision, demands|
          policy = policies[decision[:policy_id]]
          next unless writing_policy?(policy)

          fired = ViolationDetails.fired_targets(decision).compact.map { |target| demand_for(target) }
          (policy_demands(decision, policy) + fired).each do |setting, expected|
            demands[setting][policy.id] = expected unless setting.nil? || expected.nil?
          end
        end
      end

      def policy_demands(decision, policy)
        targets = policy.violation_details.nil? ? derived_targets(policy) : ViolationDetails.policy_targets(decision)

        targets.map { |target| demand_for(target) }
      end

      # A row saved before violation details existed has none yet, so the store derives them.
      # Rules it refuses demand nothing, as the engine could not evaluate them either.
      def derived_targets(policy)
        ::Gitlab::PolicyStore.violation_details_for(rules: policy.rules, trigger_type: policy.trigger_type)
      rescue ::Gitlab::PolicyStore::EngineError => error
        ::Gitlab::ErrorTracking.track_exception(error, policy_id: policy.id)
        []
      rescue ::Gitlab::PolicyStore::ValidationError
        []
      end

      def demand_for(target)
        [SettingDrift.setting_for(target[:path]), target[:expected]]
      end

      # The engine emits actions only for a matched decision, so they come from the stored row.
      def writing_policy?(policy)
        policy&.mode_enforce? &&
          policy.actions.to_a.any? { |action| ActionCatalog.writes?(action[STORED_ACTION_TYPE_KEY]) }
      end

      # Expected values carry the setting's own JSON type. Serialize them so
      # the log field keeps one type for Elasticsearch's field mapping.
      def log_conflicts(conflicted)
        conflicts = conflicted.flat_map do |setting, by_policy|
          by_policy.map do |policy_id, expected|
            { setting: setting, policy_id: policy_id, expected: Gitlab::Json.dump(expected) }
          end
        end

        log(event: 'govern_policy_conflict', conflicts: conflicts)
      end

      # TODO: take the enforcement mode from the decision once the engine
      # reports it. Until then it comes from the local policy row.
      # https://gitlab.com/gitlab-org/gitlab/-/work_items/634767
      def dispatch_actions(decision, policy, conflicted)
        return [] unless decision[:matched] && decision[:error].nil?

        decision[:actions].filter_map do |action|
          action_type = action[:action_type]

          # A gate judges a proposed change that may never commit, so a write
          # must not fire from it. The store does not refuse the pairing yet.
          next if gate_trigger? && ActionCatalog.writes?(action_type)

          unless ActionCatalog.known?(action_type)
            log(event: 'govern_unhandled_action', action_type: action_type, policy_id: policy.id)
            next
          end

          executor = ActionCatalog.executor_for(action_type, enforce: policy.mode_enforce?)
          next unless executor

          dispatch(executor, action, decision, policy, conflicted)
        end
      end

      def dispatch(executor, action, decision, policy, conflicted)
        outcome = executor.constantize.new(
          subject: subject, policy: policy, decision: decision, action: action, actor: actor,
          params: { conflicted_settings: conflicted.keys }
        ).execute

        log(event: 'govern_action_dispatched', action_type: action[:action_type], policy_id: policy.id, **outcome)

        outcome
      end

      def track_enforcement(decision, policy, evaluated_at, outcomes)
        # rubocop:disable CodeReuse/ActiveRecord -- this service is the prototype enforcement write seam
        enforcement = Govern::PolicyEnforcement.find_or_initialize_by(
          organization_id: organization_id, govern_policy_id: policy.id, project_id: subject.id
        )
        # rubocop:enable CodeReuse/ActiveRecord

        enforcement.state = EnforcementState.for(decision: decision, policy: policy, outcomes: outcomes)
        enforcement.last_evaluated_at = evaluated_at
        enforcement.save!
      end

      # A gate trigger evaluates a proposed change that may never commit.
      # GOVERN-016: filtering on triggers uses the kind, never the name.
      def gate_trigger?
        ::Gitlab::PolicyStore::Triggers.gate?(trigger)
      end
      strong_memoize_attr :gate_trigger?

      def organization_id
        subject.organization_id
      end

      def log(payload)
        Gitlab::AppJsonLogger.info(
          feature_category: :security_policy_management,
          subject_kind: :project,
          subject_id: subject.id,
          trigger: trigger,
          **payload
        )
      end
    end
  end
end
