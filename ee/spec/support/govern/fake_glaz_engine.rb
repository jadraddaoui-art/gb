# frozen_string_literal: true

module Govern
  # Evaluates setting_validation rules in Ruby, in place of the glaz engine
  # behind Gitlab::Glaz::GovernPolicyEngine#evaluate, so a spec can drive the
  # real host chain with only that one boundary replaced. A rule the engine
  # would compile to raw Rego raises here instead of passing unnoticed.
  class FakeGlazEngine
    UnsupportedRule = Class.new(StandardError)

    # principal, resource and store_authorization are accepted to honor the
    # gem's calling contract, which this double itself does not need.
    def evaluate(trigger:, context:, policies: [], resource: nil, principal: nil, store_authorization: nil) # rubocop:disable Lint/UnusedMethodArgument -- gem contract
      decisions = policies.select { |policy| policy[:trigger_type] == trigger }.map do |policy|
        decision_for(policy, context)
      end

      { decisions: decisions, undecided_policy_ids: [], identifier: SecureRandom.uuid }
    end

    private

    # The handed-over policy carries only the merged program, so the authored
    # rules are read back from the store to evaluate them in Ruby.
    def decision_for(policy, context)
      rules = Gitlab::PolicyStore.find(policy[:id]).rules
      reasons = rules.each_with_index.filter_map do |rule, index|
        reason_for(rule, index, context)
      end

      {
        policy_id: policy[:id],
        matched: reasons.any?,
        error: nil,
        actions: policy[:actions].to_a.map { |action| decision_action(action) },
        reasons: reasons,
        violation_details: policy[:violation_details].to_a.map(&:symbolize_keys)
      }
    end

    def reason_for(rule, index, context)
      unless rule['type'] == 'setting_validation'
        raise UnsupportedRule, "FakeGlazEngine only evaluates setting_validation rules, got #{rule['type'].inspect}"
      end

      setting = rule.dig('value', 'setting')
      expected = rule.dig('value', 'value')
      actual = context.dig('project', 'settings', setting)

      # Mirrors the emitted Rego's `actual != null` guard: an absent setting
      # is not enforceable on the subject, so it is skipped, not violated.
      return if actual.nil?
      return if actual == expected

      {
        message: "setting #{setting} must be #{expected}",
        details: { 'rule_index' => index, 'path' => "project.settings.#{setting}",
                   'expected' => expected, 'actual' => actual }
      }
    end

    def decision_action(action)
      {
        action_type: action['type'],
        message: action.dig('value', 'message'),
        params: action['value'] || {},
        gating: action['type'] == 'block'
      }
    end
  end

  module FakeGlazEngineHelpers
    # EvaluateService takes its engine from Gitlab::Glaz.govern_policy_engine,
    # so this one seam covers the gate and both workers.
    def stub_govern_glaz_engine
      engine = Govern::FakeGlazEngine.new
      allow(Gitlab::Glaz).to receive(:govern_policy_engine).and_return(engine)
      engine
    end
  end
end
