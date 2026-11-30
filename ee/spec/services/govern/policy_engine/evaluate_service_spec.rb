# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Govern::PolicyEngine::EvaluateService, feature_category: :security_policy_management do
  let_it_be(:group) { create(:group) }
  let_it_be(:project) { create(:project, group: group) }
  let_it_be(:actor) { create(:user) }

  let(:organization) { project.organization }
  let(:policy) do
    create(:govern_policy, :without_namespace, organization: organization,
      trigger_type: 'project.after_create', mode: :enforce)
  end

  let(:engine) { instance_double(Gitlab::Glaz::GovernPolicyEngine) }
  let(:identifier) { SecureRandom.uuid }
  let(:trigger) { 'project.after_create' }

  subject(:service) { described_class.new(subject: project, actor: actor, trigger: trigger) }

  before do
    allow(Gitlab::Glaz).to receive(:govern_policy_engine).and_return(engine)
    allow(engine).to receive(:evaluate).and_return(response)
  end

  def decision(overrides = {})
    {
      policy_id: policy.id,
      matched: true,
      actions: [{ action_type: 'set_setting', message: nil, params: { 'notify_owner' => false }, gating: false }],
      reasons: [{ message: 'drift', details: { 'path' => 'project.settings.request_access_enabled',
                                               'expected' => false,
                                               'actual' => true } }],
      error: nil
    }.merge(overrides)
  end

  def response_with(decisions:, undecided: [])
    { decisions: decisions, undecided_policy_ids: undecided, identifier: identifier }
  end

  describe 'argument validation' do
    let(:response) { response_with(decisions: []) }

    it 'refuses a trigger outside the persisted vocabulary' do
      expect { described_class.new(subject: project, actor: actor, trigger: 'sometimes') }
        .to raise_error(ArgumentError, /unknown trigger/)
    end

    it 'refuses a missing trigger' do
      expect { described_class.new(subject: project, actor: actor, trigger: nil) }
        .to raise_error(ArgumentError, /unknown trigger/)
    end

    it 'refuses a group subject: the group half left with the three-trigger model' do
      expect { described_class.new(subject: group, actor: actor, trigger: 'project.after_create') }
        .to raise_error(ArgumentError, /subject must be a Project/)
    end
  end

  describe 'the policy set' do
    let(:response) { response_with(decisions: []) }

    it 'hands the active policies of the trigger and organization to the engine, never a credential' do
      policy_set = [{ id: policy.id }]
      allow(Govern::PolicyEngine::PolicySet).to receive(:for).with(project: project, trigger: trigger)
        .and_return(policy_set)

      service.execute

      expect(engine).to have_received(:evaluate) do |**kwargs|
        expect(kwargs).to include(policies: policy_set)
        expect(kwargs).not_to have_key(:store_authorization)
      end
    end

    it 'uses the shared engine, which needs no store configuration' do
      expect(Gitlab::Glaz).to receive(:govern_policy_engine).and_return(engine)

      service.execute
    end

    context 'when more policies are active than one evaluation covers' do
      before do
        allow(Govern::PolicyEngine::PolicySet).to receive(:for)
          .and_raise(Govern::PolicyEngine::PolicySet::TooManyPolicies, 'more than 100 active policies')
      end

      it 'fails closed: undecidable, tracked, nothing evaluated', :aggregate_failures do
        expect(::Gitlab::ErrorTracking).to receive(:track_exception)
          .with(an_instance_of(Govern::PolicyEngine::PolicySet::TooManyPolicies),
            a_hash_including(subject_id: project.id, trigger: trigger))

        result = service.execute

        expect(result.verdict).to eq(:undecidable)
        expect(result.error).to include('more than 100')
        expect(result.error_kind).to eq(:invalid_input)
        expect(engine).not_to have_received(:evaluate)
      end
    end

    context 'when a policy has no rule program to hand over' do
      before do
        allow(Govern::PolicyEngine::PolicySet).to receive(:for)
          .and_raise(Govern::PolicyEngine::PolicySet::InvalidPolicy, 'policy 1: rule 0 has no compiled rego to merge')
      end

      it 'fails closed rather than evaluating the rest', :aggregate_failures do
        expect(::Gitlab::ErrorTracking).to receive(:track_exception)

        result = service.execute

        expect(result.verdict).to eq(:undecidable)
        expect(result.error).to include('no compiled rego')
        expect(result.error_kind).to eq(:invalid_input)
        expect(engine).not_to have_received(:evaluate)
      end
    end

    context 'when the store fails to list the policies' do
      before do
        allow(Gitlab::PolicyStore).to receive(:list).and_raise(Gitlab::PolicyStore::Error, 'store unreachable')
      end

      it 'fails closed as a policy store error, apart from invalid input', :aggregate_failures do
        expect(::Gitlab::ErrorTracking).to receive(:track_exception)
          .with(an_instance_of(Gitlab::PolicyStore::Error), a_hash_including(subject_id: project.id))

        result = service.execute

        expect(result.verdict).to eq(:undecidable)
        expect(result.error).to eq('store unreachable')
        expect(result.error_kind).to eq(:policy_store_error)
        expect(engine).not_to have_received(:evaluate)
      end
    end
  end

  describe 'the trigger pass-through' do
    let(:response) { response_with(decisions: []) }

    it 'evaluates each settings trigger as given, the engine-internal one included', :aggregate_failures do
      ['project.before_settings_update', 'project.after_create', 'project.after_transfer',
        'project.scheduled_settings_drift_check'].each do |trigger|
        described_class.new(subject: project, actor: actor, trigger: trigger).execute

        expect(engine).to have_received(:evaluate)
          .with(hash_including(trigger: trigger))
      end
    end
  end

  context 'when no policy applies' do
    let(:response) { response_with(decisions: []) }

    it 'allows and records nothing', :aggregate_failures do
      result = service.execute

      expect(result.verdict).to eq(:allow)
      expect(result.identifier).to eq(identifier)
      expect(Govern::PolicyEvaluation.count).to eq(0)
    end
  end

  context 'when a policy matches in enforce mode at the create point' do
    let(:response) { response_with(decisions: [decision]) }

    it 'records the evaluation with its violation', :aggregate_failures do
      expect { service.execute }.to change { Govern::PolicyEvaluation.count }.by(1)
        .and change { Govern::PolicyViolation.count }.by(1)

      evaluation = Govern::PolicyEvaluation.last
      expect(evaluation).to have_attributes(
        trigger_type: 'project.after_create', mode: 'enforce', verdict: 'deny', project_id: project.id,
        user_id: actor.id
      )
      expect(evaluation.violations.sole.details).to include(
        'path' => 'project.settings.request_access_enabled', 'expected' => false, 'message' => 'drift'
      )
    end

    it 'dispatches the write half and completes the enforcement on success', :aggregate_failures do
      executor = instance_double(Govern::PolicyEngine::ConvergeProjectSettingExecutor,
        execute: { outcome: :converged, note: 'done' })
      allow(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to receive(:new).and_return(executor)

      service.execute

      expect(executor).to have_received(:execute)
      expect(Govern::PolicyEnforcement.sole).to have_attributes(
        govern_policy_id: policy.id, project_id: project.id, state: 'completed'
      )
    end

    it 'fails the enforcement when the write does not stick' do
      executor = instance_double(Govern::PolicyEngine::ConvergeProjectSettingExecutor,
        execute: { outcome: :converge_ineffective, note: 'cascade' })
      allow(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to receive(:new).and_return(executor)

      service.execute

      expect(Govern::PolicyEnforcement.sole.state).to eq('failed')
    end

    it 'records the evaluation but leaves the enforcement row alone when dispatch_if rejects the decision',
      :aggregate_failures do
      enforcement = create(:govern_policy_enforcement, policy: policy, project: project, state: :failed,
        last_evaluated_at: 1.day.ago)
      expect(Govern::PolicyEngine::ConvergeProjectSettingExecutor).not_to receive(:new)

      expect do
        described_class.new(subject: project, actor: actor, trigger: 'project.after_create',
          dispatch_if: ->(_decision, _policy) { false }).execute
      end.to change { Govern::PolicyEvaluation.count }.by(1)
        .and not_change { enforcement.reload.attributes }
    end

    context 'with an action type the catalog does not know' do
      let(:response) do
        response_with(decisions: [decision(actions: [
          { action_type: 'require_approval', message: nil, params: {}, gating: false }
        ])])
      end

      it 'records the decision and reports the action as unhandled' do
        allow(Gitlab::AppJsonLogger).to receive(:info)

        expect { service.execute }.to change { Govern::PolicyEvaluation.count }.by(1)

        expect(Gitlab::AppJsonLogger).to have_received(:info)
          .with(a_hash_including(event: 'govern_unhandled_action', action_type: 'require_approval'))
        expect(Govern::PolicyEnforcement.sole.state).to eq('active')
      end
    end

    context 'when firing on the transfer trigger' do
      let(:trigger) { 'project.after_transfer' }

      it 'dispatches the write half and records the transferred trigger', :aggregate_failures do
        executor = instance_double(Govern::PolicyEngine::ConvergeProjectSettingExecutor,
          execute: { outcome: :converged, note: 'done' })
        allow(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to receive(:new).and_return(executor)

        service.execute

        expect(executor).to have_received(:execute)
        expect(Govern::PolicyEvaluation.sole.trigger_type).to eq('project.after_transfer')
      end
    end
  end

  context 'when a policy complies' do
    let(:response) { response_with(decisions: [decision(matched: false, actions: [], reasons: [])]) }

    it 'records an allow evaluation without violations and completes the enforcement', :aggregate_failures do
      service.execute

      evaluation = Govern::PolicyEvaluation.sole
      expect(evaluation.verdict).to eq('allow')
      expect(evaluation.violations).to be_empty
      expect(Govern::PolicyEnforcement.sole.state).to eq('completed')
    end
  end

  context 'when a decision names a policy the monolith does not know' do
    let(:response) { response_with(decisions: [decision(policy_id: non_existing_record_id)]) }

    it 'records nothing for it and reports it', :aggregate_failures do
      allow(Gitlab::AppJsonLogger).to receive(:info)

      service.execute

      expect(Govern::PolicyEvaluation.count).to eq(0)
      expect(Gitlab::AppJsonLogger).to have_received(:info)
        .with(a_hash_including(event: 'govern_unknown_policy'))
    end
  end

  context 'when a policy matches on a gate trigger' do
    let(:trigger) { 'project.before_settings_update' }
    let(:policy) do
      create(:govern_policy, :without_namespace, organization: organization,
        trigger_type: 'project.before_settings_update', mode: :enforce)
    end

    # Nothing stops a saved policy from pairing set_setting with a gate
    # trigger yet, so the processor itself must keep a proposal run read-only.
    let(:response) do
      response_with(decisions: [decision(actions: [
        { action_type: 'log_audit_trail', message: nil, params: {}, gating: false },
        { action_type: 'set_setting', message: nil, params: {}, gating: false }
      ])])
    end

    it 'records the proposal evaluation but tracks no enforcement and dispatches no write', :aggregate_failures do
      expect(Govern::PolicyEngine::ConvergeProjectSettingExecutor).not_to receive(:new)

      result = service.execute

      expect(Govern::PolicyEvaluation.sole.trigger_type).to eq('project.before_settings_update')
      expect(Govern::PolicyEnforcement.count).to eq(0)
      expect(result.policies).to eq(policy.id => policy)
    end
  end

  context 'when a policy matches on the drift check' do
    let(:trigger) { 'project.scheduled_settings_drift_check' }
    let(:policy) do
      create(:govern_policy, :without_namespace, organization: organization,
        trigger_type: 'project.after_create', mode: :enforce)
    end

    # set_setting fires at the scan point too, so the observe case is a
    # decision that carries no write action at all.
    let(:response) { response_with(decisions: [decision(actions: [])]) }

    it 'observes without a set_setting action: records only, dispatches no write', :aggregate_failures do
      expect(Govern::PolicyEngine::ConvergeProjectSettingExecutor).not_to receive(:new)

      service.execute

      expect(Govern::PolicyEvaluation.sole.trigger_type).to eq('project.scheduled_settings_drift_check')
      expect(Govern::PolicyEnforcement.sole.state).to eq('active')
    end

    context 'with a set_setting action' do
      let(:response) do
        response_with(decisions: [decision(actions: [
          { action_type: 'set_setting', message: nil, params: {}, gating: false }
        ])])
      end

      it 'dispatches the write and completes the enforcement (drift correction)', :aggregate_failures do
        executor = instance_double(Govern::PolicyEngine::ConvergeProjectSettingExecutor,
          execute: { outcome: :converged, note: 'done' })
        allow(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to receive(:new).and_return(executor)

        service.execute

        expect(executor).to have_received(:execute)
        expect(Govern::PolicyEnforcement.sole.state).to eq('completed')
      end

      it 'does not dispatch for a decision dispatch_if rejects' do
        expect(Govern::PolicyEngine::ConvergeProjectSettingExecutor).not_to receive(:new)

        described_class.new(subject: project, actor: actor, trigger: trigger,
          dispatch_if: ->(_decision, _policy) { false }).execute
      end
    end
  end

  context 'when two enforce policies demand different values for one setting' do
    def details_for(expected, setting: 'request_access_enabled')
      [{ path: "project.settings.#{setting}", expected: expected }]
    end

    let(:other_policy) do
      create(:govern_policy, :without_namespace, organization: organization,
        trigger_type: 'project.after_create', mode: :enforce)
    end

    let(:other_details) { details_for(true) }

    # Opposite boolean demands never match together: the project complies with one of them,
    # and the engine emits no actions for that unmatched decision.
    let(:response) do
      response_with(decisions: [
        decision(violation_details: details_for(false)),
        decision(policy_id: other_policy.id, matched: false, actions: [], reasons: [],
          violation_details: other_details)
      ])
    end

    before do
      [policy, other_policy].each do |enforcing|
        enforcing.update!(actions: [{ 'type' => 'set_setting' }], violation_details: [])
      end
    end

    shared_examples 'reports no conflict' do
      it 'does not log a conflict' do
        allow(Gitlab::AppJsonLogger).to receive(:info)
        allow(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to receive(:new).and_call_original

        service.execute

        expect(Gitlab::AppJsonLogger).not_to have_received(:info)
          .with(a_hash_including(event: 'govern_policy_conflict'))
      end
    end

    it 'reports the conflict and passes it on to the matched executor in the executor params',
      :aggregate_failures do
      allow(Gitlab::AppJsonLogger).to receive(:info)
      allow(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to receive(:new).and_call_original

      service.execute

      expect(Gitlab::AppJsonLogger).to have_received(:info).with(a_hash_including(
        event: 'govern_policy_conflict',
        conflicts: match_array([
          { setting: 'request_access_enabled', policy_id: policy.id, expected: 'false' },
          { setting: 'request_access_enabled', policy_id: other_policy.id, expected: 'true' }
        ])
      ))
      expect(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to have_received(:new)
        .with(hash_including(params: { conflicted_settings: ['request_access_enabled'] })).once
    end

    context 'when a policy forwards no details and demands through its fired target' do
      let(:response) do
        response_with(decisions: [
          decision,
          decision(policy_id: other_policy.id, matched: false, violation_details: other_details)
        ])
      end

      it 'reports the conflict' do
        allow(Gitlab::AppJsonLogger).to receive(:info)
        allow(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to receive(:new).and_call_original

        service.execute

        expect(Gitlab::AppJsonLogger).to have_received(:info)
          .with(a_hash_including(event: 'govern_policy_conflict'))
      end
    end

    context 'when the fired target agrees with the other policy over the forwarded details' do
      let(:fired_reason) do
        { message: 'drift', details: { 'path' => 'project.settings.request_access_enabled', 'expected' => false } }
      end

      let(:response) do
        response_with(decisions: [
          decision(violation_details: details_for(true), reasons: [fired_reason]),
          decision(policy_id: other_policy.id, matched: false, violation_details: details_for(false))
        ])
      end

      it_behaves_like 'reports no conflict'
    end

    context 'when the compliant policy has not derived its violation details' do
      let(:other_details) { [] }

      before do
        other_policy.update_columns(violation_details: nil)
        allow(Gitlab::PolicyStore).to receive(:violation_details_for)
          .with(rules: other_policy.rules, trigger_type: other_policy.trigger_type)
          .and_return(details_for(true))
      end

      it 'reads the demand from the details the store derives for its rules' do
        allow(Gitlab::AppJsonLogger).to receive(:info)
        allow(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to receive(:new).and_call_original

        service.execute

        expect(Gitlab::AppJsonLogger).to have_received(:info)
          .with(a_hash_including(event: 'govern_policy_conflict'))
      end
    end

    context 'when the store refuses the rules of a policy without derived details' do
      before do
        other_policy.update_columns(violation_details: nil)
        allow(Gitlab::PolicyStore).to receive(:violation_details_for)
          .and_raise(Gitlab::PolicyStore::ValidationError, 'invalid rules')
      end

      it_behaves_like 'reports no conflict'
    end

    context 'when the engine faults deriving the details of a policy without them' do
      before do
        other_policy.update_columns(violation_details: nil)
        allow(Gitlab::PolicyStore).to receive(:violation_details_for).and_raise(Gitlab::PolicyStore::EngineError)
      end

      it_behaves_like 'reports no conflict'

      it 'tracks the error' do
        expect(::Gitlab::ErrorTracking).to receive(:track_exception)
          .with(an_instance_of(Gitlab::PolicyStore::EngineError), policy_id: other_policy.id)

        service.execute
      end
    end

    context 'when the other policy stores no write action' do
      before do
        other_policy.update!(actions: [{ 'type' => 'block' }])
      end

      it_behaves_like 'reports no conflict'
    end

    context 'when a path carries no expected value' do
      let(:other_details) { [{ path: 'project.settings.request_access_enabled' }] }

      it_behaves_like 'reports no conflict'
    end

    context 'when a path is not a project setting' do
      let(:response) do
        response_with(decisions: [
          decision(reasons: [], violation_details: [{ path: 'project.archived', expected: false }]),
          decision(policy_id: other_policy.id, violation_details: [{ path: 'project.archived', expected: true }])
        ])
      end

      it_behaves_like 'reports no conflict'
    end

    context 'when the other policy does not enforce' do
      let(:other_policy) do
        create(:govern_policy, :without_namespace, organization: organization,
          trigger_type: 'project.after_create', mode: :warn)
      end

      it_behaves_like 'reports no conflict'
    end

    context 'when numeric demands differ only in type' do
      let(:response) do
        response_with(decisions: [
          decision(reasons: [], violation_details: details_for(1, setting: 'max_artifacts_size')),
          decision(policy_id: other_policy.id, reasons: [],
            violation_details: details_for(1.0, setting: 'max_artifacts_size'))
        ])
      end

      it_behaves_like 'reports no conflict'
    end

    context 'when the two policies agree on the expected value' do
      # Agreeing demands match together, so both executors run.
      let(:response) do
        response_with(decisions: [
          decision(violation_details: details_for(false)),
          decision(policy_id: other_policy.id, violation_details: details_for(false))
        ])
      end

      it 'does not conflict, and tells every executor so', :aggregate_failures do
        allow(Gitlab::AppJsonLogger).to receive(:info)
        allow(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to receive(:new).and_call_original

        service.execute

        expect(Gitlab::AppJsonLogger).not_to have_received(:info)
          .with(a_hash_including(event: 'govern_policy_conflict'))
        expect(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to have_received(:new)
          .with(hash_including(params: { conflicted_settings: [] })).twice
      end
    end

    context 'when the evaluation runs on a gate trigger' do
      let(:trigger) { 'project.before_settings_update' }

      it 'skips the check, because a gate evaluation writes nothing back', :aggregate_failures do
        allow(Gitlab::AppJsonLogger).to receive(:info)
        allow(Govern::PolicyEngine::ConvergeProjectSettingExecutor).to receive(:new).and_return(
          instance_double(Govern::PolicyEngine::ConvergeProjectSettingExecutor,
            execute: { outcome: :converged, note: 'done' })
        )

        service.execute

        expect(Gitlab::AppJsonLogger).not_to have_received(:info)
          .with(a_hash_including(event: 'govern_policy_conflict'))
      end
    end
  end

  context 'when the matched policy is in audit mode' do
    let(:policy) do
      create(:govern_policy, :without_namespace, organization: organization,
        trigger_type: 'project.after_create', mode: :audit)
    end

    let(:response) { response_with(decisions: [decision]) }

    it 'records but never dispatches state-changing actions, leaving the violation open', :aggregate_failures do
      expect(Govern::PolicyEngine::ConvergeProjectSettingExecutor).not_to receive(:new)

      expect { service.execute }.to change { Govern::PolicyEvaluation.count }.by(1)
      expect(Govern::PolicyEnforcement.sole.state).to eq('active')
    end

    context 'with a log_audit_trail action' do
      let(:response) do
        response_with(decisions: [decision(actions: [
          { action_type: 'log_audit_trail', message: nil, params: {}, gating: false }
        ])])
      end

      it 'dispatches the observing action despite audit mode (US2: the trail IS the rollout)', :aggregate_failures do
        executor = instance_double(Govern::PolicyEngine::LogAuditTrailExecutor,
          execute: { outcome: :audit_logged, setting: 'request_access_enabled', note: 'recorded' })
        allow(Govern::PolicyEngine::LogAuditTrailExecutor).to receive(:new).and_return(executor)

        service.execute

        expect(executor).to have_received(:execute)
        expect(Govern::PolicyEnforcement.sole.state).to eq('active')
      end
    end
  end

  context 'when the enforcement write fails' do
    let(:response) { response_with(decisions: [decision]) }

    it 'takes the evaluation down with it, so a retry records one row', :aggregate_failures do
      allow_next_instance_of(Govern::PolicyEnforcement) do |enforcement|
        allow(enforcement).to receive(:save!).and_raise(ActiveRecord::StatementInvalid)
      end

      expect { service.execute }.to raise_error(ActiveRecord::StatementInvalid)
      expect(Govern::PolicyEvaluation.count).to eq(0)
      expect(Govern::PolicyViolation.count).to eq(0)
    end
  end

  context 'when a decision gates' do
    let(:response) do
      response_with(decisions: [decision(actions: [{ action_type: 'block', message: nil, params: {},
                                                     gating: true }])])
    end

    it 'denies' do
      expect(service.execute.verdict).to eq(:deny)
    end
  end

  context 'when a policy is undecided' do
    let(:response) do
      response_with(decisions: [decision(matched: false, actions: [], reasons: [], error: 'rego broke')],
        undecided: [policy.id])
    end

    it 'is undecidable, records deny fail-closed, and fails the enforcement', :aggregate_failures do
      result = service.execute

      expect(result.verdict).to eq(:undecidable)
      expect(Govern::PolicyEvaluation.sole.verdict).to eq('deny')
      expect(Govern::PolicyEnforcement.sole.state).to eq('failed')
    end
  end

  context 'when the engine faults' do
    let(:response) { nil }

    before do
      allow(engine).to receive(:evaluate).and_raise(RuntimeError, 'could not start the policy lookup thread')
    end

    it 'fails closed as an engine runtime error: nothing recorded, nothing dispatched', :aggregate_failures do
      expect(Govern::PolicyEngine::ConvergeProjectSettingExecutor).not_to receive(:new)
      expect(::Gitlab::ErrorTracking).to receive(:track_exception)
        .with(an_instance_of(RuntimeError), a_hash_including(subject_id: project.id, trigger: trigger))

      result = service.execute

      expect(result.verdict).to eq(:undecidable)
      expect(result.error).to include('lookup thread')
      expect(result.error_kind).to eq(:engine_runtime_error)
      expect(Govern::PolicyEvaluation.count).to eq(0)
      expect(Govern::PolicyEnforcement.count).to eq(0)
    end
  end

  context 'when the engine rejects the input' do
    let(:response) { nil }

    before do
      allow(engine).to receive(:evaluate).and_raise(ArgumentError, 'context exceeds 1 MiB')
    end

    it 'fails closed as an engine argument error', :aggregate_failures do
      expect(::Gitlab::ErrorTracking).to receive(:track_exception)
        .with(an_instance_of(ArgumentError), a_hash_including(subject_id: project.id, trigger: trigger))

      result = service.execute

      expect(result.verdict).to eq(:undecidable)
      expect(result.error).to include('1 MiB')
      expect(result.error_kind).to eq(:engine_argument_error)
      expect(Govern::PolicyEvaluation.count).to eq(0)
    end
  end

  context 'when the project context cannot be built' do
    let(:response) { nil }

    before do
      allow(Govern::PolicyEngine::ProjectSettingsContext).to receive(:build).and_raise(RuntimeError, 'no route')
    end

    it 'fails closed as invalid input without calling the engine', :aggregate_failures do
      expect(::Gitlab::ErrorTracking).to receive(:track_exception)
        .with(an_instance_of(RuntimeError), a_hash_including(subject_id: project.id, trigger: trigger))

      result = service.execute

      expect(result.verdict).to eq(:undecidable)
      expect(result.error).to eq('no route')
      expect(result.error_kind).to eq(:invalid_input)
      expect(engine).not_to have_received(:evaluate)
    end
  end

  context 'when the recorder faults' do
    let(:response) { response_with(decisions: [decision]) }

    before do
      allow(Gitlab::PolicyStore).to receive(:record_evaluation)
        .and_raise(Gitlab::PolicyStore::ValidationError, 'verdict is not included in the list')
    end

    # Reporting :undecidable here would say nothing happened, which a
    # partly dispatched evaluation makes untrue.
    it 'propagates rather than reporting an undecidable evaluation' do
      expect { service.execute }
        .to raise_error(Gitlab::PolicyStore::ValidationError, /verdict is not included/)
    end
  end
end
