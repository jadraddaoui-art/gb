# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Govern::PolicyEngine::ConvergeProjectSettingExecutor, feature_category: :security_policy_management do
  let_it_be(:group) { create(:group) }
  let_it_be_with_reload(:project) { create(:project, group: group) }
  let_it_be(:actor) { Users::Internal.in_organization(project.organization_id).admin_bot }

  let(:policy) do
    build_stubbed(:govern_policy, :without_namespace, organization: project.organization,
      trigger_type: 'project.after_create', mode: :enforce)
  end

  let(:action) do
    { action_type: 'set_setting', message: nil, params: { 'notify_owner' => false }, gating: false }
  end

  def executor_for(setting:, expected:, actual:, conflicted_settings: [])
    decision = {
      policy_id: policy.id,
      matched: true,
      actions: [action],
      reasons: [{ message: 'drift',
                  details: { 'path' => "project.settings.#{setting}", 'expected' => expected,
                             'actual' => actual } }],
      error: nil
    }

    described_class.new(subject: project, policy: policy, decision: decision, action: action, actor: actor,
      params: { conflicted_settings: conflicted_settings })
  end

  it 'writes the expected value the decision fired with, never one read from the policy rules',
    :aggregate_failures do
    policy_with_rule = build_stubbed(:govern_policy, :without_namespace, organization: project.organization,
      trigger_type: 'project.after_create', mode: :enforce,
      rules: [{ 'type' => 'setting_validation',
                'value' => { 'setting' => 'squash_option', 'value' => 'never' } }])
    project.project_setting.update!(squash_option: 'always')

    decision = {
      policy_id: policy_with_rule.id, matched: true, actions: [action], error: nil,
      reasons: [{ message: 'drift',
                  details: { 'path' => 'project.settings.squash_option', 'expected' => 'default_off',
                             'actual' => 'always' } }]
    }

    result = described_class.new(subject: project, policy: policy_with_rule, decision: decision,
      action: action, actor: actor).execute

    expect(result[:outcome]).to eq(:converged), -> { result.inspect }
    expect(project.project_setting.reload.squash_option).to eq('default_off')
  end

  it 'reverts a drifted project column through Projects::UpdateService', :aggregate_failures do
    project.update_column(:request_access_enabled, true)

    result = executor_for(setting: 'request_access_enabled', expected: false, actual: true).execute

    expect(result[:outcome]).to eq(:converged), -> { result.inspect }
    expect(project.reload.request_access_enabled).to be(false)
  end

  it 'reverts a nested feature setting', :aggregate_failures do
    project.project_feature.update_column(:builds_access_level, ProjectFeature::DISABLED)

    result = executor_for(setting: 'builds_access_level', expected: 'enabled', actual: 'disabled').execute

    expect(result[:outcome]).to eq(:converged), -> { result.inspect }
    expect(project.reload.project_feature.builds_access_level).to eq(ProjectFeature::ENABLED)
  end

  it 'reverts every drifted setting the decision carries and aggregates the outcome', :aggregate_failures do
    project.update_column(:request_access_enabled, true)
    project.project_setting.update!(squash_option: 'always')

    decision = {
      policy_id: policy.id, matched: true, actions: [action], error: nil,
      reasons: [
        { message: 'drift', details: { 'path' => 'project.settings.request_access_enabled',
                                       'expected' => false, 'actual' => true } },
        { message: 'drift',
          details: { 'path' => 'project.settings.squash_option', 'expected' => 'default_off', 'actual' => 'always' } }
      ]
    }

    result = described_class.new(subject: project, policy: policy, decision: decision,
      action: action, actor: actor).execute

    expect(result[:outcome]).to eq(:converged), -> { result.inspect }
    expect(result[:setting]).to eq('request_access_enabled,squash_option')
    expect(project.reload.request_access_enabled).to be(false)
    expect(project.project_setting.reload.squash_option).to eq('default_off')
  end

  it 'reports the worst outcome when one of several settings cannot be converged', :aggregate_failures do
    project.update_column(:request_access_enabled, true)

    decision = {
      policy_id: policy.id, matched: true, actions: [action], error: nil,
      reasons: [
        { message: 'drift', details: { 'path' => 'project.settings.request_access_enabled',
                                       'expected' => false, 'actual' => true } },
        { message: 'drift', details: { 'path' => 'project.settings.no_such_setting', 'expected' => true } }
      ]
    }

    result = described_class.new(subject: project, policy: policy, decision: decision,
      action: action, actor: actor).execute

    expect(result[:outcome]).to eq(:converge_rejected), -> { result.inspect }
    expect(result[:note]).to include('no write mapping')
    # The writable setting was still fixed before the aggregate came back failed.
    expect(project.reload.request_access_enabled).to be(false)
  end

  it 'converges the license-gated security setting through its own row', :aggregate_failures do
    stub_licensed_features(secret_push_protection: true)
    project.security_setting.update!(secret_push_protection_enabled: false)

    result = executor_for(setting: 'secret_push_protection_enabled', expected: true, actual: false).execute

    expect(result[:outcome]).to eq(:converged), -> { result.inspect }
    expect(project.security_setting.reload.secret_push_protection_enabled).to be(true)
  end

  it 'rejects a security-setting write when the project has no row', :aggregate_failures do
    stub_licensed_features(secret_push_protection: true)
    project.security_setting.destroy!

    decision = {
      policy_id: policy.id, matched: true, actions: [action], error: nil,
      reasons: [{ message: 'drift',
                  details: { 'path' => 'project.settings.secret_push_protection_enabled',
                             'expected' => true } }]
    }

    result = described_class.new(subject: project, policy: policy, decision: decision,
      action: action, actor: actor).execute

    expect(result[:outcome]).to eq(:converge_rejected)
    expect(result[:note]).to include('no security settings row')
  end

  it 'rejects without writing when the fired target carries no expected value', :aggregate_failures do
    project.update_column(:request_access_enabled, true)
    policy_with_rule = build_stubbed(:govern_policy, :without_namespace, organization: project.organization,
      trigger_type: 'project.after_create', mode: :enforce,
      rules: [{ 'type' => 'setting_validation',
                'value' => { 'setting' => 'request_access_enabled', 'value' => false } }])
    decision = {
      policy_id: policy.id, matched: true, actions: [action], error: nil,
      reasons: [{ message: 'drift', details: { 'path' => 'project.settings.request_access_enabled' } }]
    }

    result = described_class.new(subject: project, policy: policy_with_rule, decision: decision,
      action: action, actor: actor).execute

    expect(result[:outcome]).to eq(:converge_rejected)
    expect(result[:note]).to include('no expected value')
    expect(project.reload.request_access_enabled).to be(true)
  end

  it 'rejects, tracks, and reloads the project when the write raises', :aggregate_failures do
    project.update_column(:request_access_enabled, true)
    allow(Projects::UpdateService).to receive(:new).and_raise(ActiveRecord::StatementInvalid, 'write exploded')

    # The tracking helper raises in the test environment, which would hide
    # the production fail-soft path this example exists for.
    expect(::Gitlab::ErrorTracking).to receive(:track_and_raise_for_dev_exception)
      .with(an_instance_of(ActiveRecord::StatementInvalid),
        project_id: project.id, setting: 'request_access_enabled')

    result = executor_for(setting: 'request_access_enabled', expected: false, actual: true).execute

    expect(result[:outcome]).to eq(:converge_rejected)
    expect(result[:note]).to include('unexpected error while writing setting request_access_enabled')
    expect(project.reload.read_attribute(:request_access_enabled)).to be(true)
  end

  it 'is a noop when the setting already matches' do
    result = executor_for(setting: 'request_access_enabled',
      expected: project.request_access_enabled, actual: !project.request_access_enabled).execute

    expect(result[:outcome]).to eq(:converge_noop)
  end

  it 'reports stale drift without writing: the setting changed again after evaluation', :aggregate_failures do
    # The violation saw 'always' where it expected 'never'. By execution time
    # a user had moved it to a third value the policy never saw, and that
    # value may still violate, so the outcome must not read as resolved.
    project.project_setting.update!(squash_option: 'default_on')

    result = executor_for(setting: 'squash_option', expected: 'never', actual: 'always').execute

    expect(result[:outcome]).to eq(:converge_stale)
    expect(result[:note]).to include('stale drift')
    expect(project.project_setting.reload.squash_option).to eq('default_on')
  end

  it 'reports stale over converged when only part of the drift was fixable', :aggregate_failures do
    project.update_column(:request_access_enabled, true)
    project.project_setting.update!(squash_option: 'default_on')

    decision = {
      policy_id: policy.id, matched: true, actions: [action], error: nil,
      reasons: [
        { message: 'drift', details: { 'path' => 'project.settings.request_access_enabled',
                                       'expected' => false, 'actual' => true } },
        { message: 'drift',
          details: { 'path' => 'project.settings.squash_option', 'expected' => 'never', 'actual' => 'always' } }
      ]
    }

    result = described_class.new(subject: project, policy: policy, decision: decision,
      action: action, actor: actor).execute

    # The fixable setting still converged, but the aggregate stays open so the
    # enforcement row does not read compliant while a violation may stand.
    expect(result[:outcome]).to eq(:converge_stale), -> { result.inspect }
    expect(project.reload.request_access_enabled).to be(false)
  end

  it 'rejects when the write fails validation' do
    project.project_feature.update_columns(
      repository_access_level: ProjectFeature::DISABLED,
      merge_requests_access_level: ProjectFeature::DISABLED,
      builds_access_level: ProjectFeature::DISABLED
    )

    result = executor_for(setting: 'merge_requests_access_level', expected: 'enabled', actual: 'disabled').execute

    expect(result[:outcome]).to eq(:converge_rejected)
  end

  it 'converges the own column even when an upper level would win at resolution time', :aggregate_failures do
    stub_licensed_features(admin_merge_request_approvers_rules: true)
    stub_ee_application_setting(prevent_merge_requests_author_approval: true)
    project.update_column(:merge_requests_author_approval, true)

    # The write targets and re-reads the stored column, so an instance-level
    # prevention neither blocks nor hides the converge. The catalog refuses
    # a permissive target at save time; only the strict direction gets here.
    result = executor_for(setting: 'allow_author_approval', expected: false, actual: true).execute

    expect(result[:outcome]).to eq(:converged), -> { result.inspect }
    expect(project.reload.read_attribute(:merge_requests_author_approval)).to be(false)
  end

  it 'rejects an unknown visibility value without touching the project', :aggregate_failures do
    project.update_column(:visibility_level, Gitlab::VisibilityLevel::INTERNAL)

    # The level cast refuses 'publik' instead of falling back to private, so
    # a bad expected value never changes the project's visibility.
    result = executor_for(setting: 'visibility', expected: 'publik', actual: 'internal').execute

    expect(result[:outcome]).to eq(:converge_rejected), -> { result.inspect }
    expect(result[:note]).to include('no write mapping')
    expect(project.reload.visibility).to eq('internal')
  end

  it 'reports converge_ineffective when the write path coerces the expected value', :aggregate_failures do
    project.update_column(:request_access_enabled, true)

    # A write that reports success while the stored value stays put, as a
    # callback or cascade dropping the value on the way in would.
    allow_next_instance_of(Projects::UpdateService) do |service|
      allow(service).to receive(:execute).and_return({ status: :success })
    end

    result = executor_for(setting: 'request_access_enabled', expected: false, actual: true).execute

    expect(result[:outcome]).to eq(:converge_ineffective), -> { result.inspect }
    expect(result[:note]).to include('still disagrees')
  end

  it 'reports converge_conflict without writing when the setting is conflicted', :aggregate_failures do
    project.update_column(:request_access_enabled, true)

    result = executor_for(setting: 'request_access_enabled', expected: false, actual: true,
      conflicted_settings: ['request_access_enabled']).execute

    expect(result[:outcome]).to eq(:converge_conflict)
    expect(project.reload.read_attribute(:request_access_enabled)).to be(true)
  end

  it 'rejects when the violation carries no revert detail' do
    decision = { policy_id: policy.id, matched: true, actions: [action],
                 reasons: [{ message: 'drift', details: {} }], error: nil }

    result = described_class.new(subject: project, policy: policy, decision: decision,
      action: action, actor: actor).execute

    expect(result[:outcome]).to eq(:converge_rejected)
  end

  it 'rejects when the decision carries no reasons at all' do
    decision = { policy_id: policy.id, matched: true, actions: [action], reasons: nil, error: nil }

    result = described_class.new(subject: project, policy: policy, decision: decision,
      action: action, actor: actor).execute

    expect(result[:outcome]).to eq(:converge_rejected)
  end

  it 'rejects when the project was deleted after the evaluation', :aggregate_failures do
    gone = build_stubbed(:project, id: non_existing_record_id)

    decision = {
      policy_id: policy.id, matched: true, actions: [action], error: nil,
      reasons: [{ message: 'drift', details: { 'path' => 'project.settings.request_access_enabled',
                                               'expected' => false, 'actual' => true } }]
    }

    result = described_class.new(subject: gone, policy: policy, decision: decision,
      action: action, actor: actor).execute

    expect(result[:outcome]).to eq(:converge_rejected)
    expect(result[:setting]).to be_nil
    expect(result[:note]).to include('project no longer exists')
  end

  it 'does not run the settings gate on its own write: the engine already decided it', :aggregate_failures do
    project.update_column(:request_access_enabled, true)

    expect(Govern::PolicyEngine::SettingsChangeGate).not_to receive(:for_project)

    result = executor_for(setting: 'request_access_enabled', expected: false, actual: true).execute

    expect(result[:outcome]).to eq(:converged), -> { result.inspect }
    expect(project.reload.request_access_enabled).to be(false)
  end

  it 'rejects the security-setting write when the tier does not license it', :aggregate_failures do
    project.security_setting.update!(secret_push_protection_enabled: false)

    # No recorded actual, as a custom Rego detail: the unlicensed context
    # omits the setting, so a recorded actual would read as stale instead.
    decision = {
      policy_id: policy.id, matched: true, actions: [action], error: nil,
      reasons: [{ message: 'drift',
                  details: { 'path' => 'project.settings.secret_push_protection_enabled', 'expected' => true } }]
    }

    result = described_class.new(subject: project, policy: policy, decision: decision,
      action: action, actor: actor).execute

    expect(result[:outcome]).to eq(:converge_rejected)
    expect(result[:note]).to include('not licensed')
    expect(project.security_setting.reload.secret_push_protection_enabled).to be(false)
  end
end
