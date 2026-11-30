# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Govern::PolicyEngine::OrganizationSettingsDriftCheckWorker, feature_category: :security_policy_management do
  let_it_be(:organization) { create(:organization) }

  let(:job_args) { [organization.id] }

  subject(:worker) { described_class.new }

  include_context 'with the policy store experiment active'

  it_behaves_like 'an idempotent worker'

  it 'retries like a plain worker' do
    expect(described_class.sidekiq_options['retry']).not_to be(false)
  end

  it 'deduplicates until executed and reschedules the colliding job once', :aggregate_failures do
    expect(described_class.get_deduplicate_strategy).to eq(:until_executed)
    expect(described_class.get_deduplication_options).to include(if_deduplicated: :reschedule_once)
  end

  it 'runs the organization through the service, passing the targeted policy on' do
    expect_next_instance_of(Govern::PolicyEngine::OrganizationSettingsDriftCheckService,
      organization: organization, govern_policy_id: 7) do |service|
      expect(service).to receive(:execute).and_call_original
    end

    worker.perform(organization.id, 7)
  end

  context 'when the daily sweep has queued a full run for the organization', :clean_gitlab_redis_shared_state do
    before do
      described_class.full_run_lease(organization.id).try_obtain
    end

    it 'skips a targeted run and leaves the lease held' do
      expect(Govern::PolicyEngine::OrganizationSettingsDriftCheckService).not_to receive(:new)

      worker.perform(organization.id, 7)

      expect(described_class.full_run_lease(organization.id).exists?).to be(true)
    end

    it 'runs the full run and releases the lease, so later targeted runs go ahead' do
      expect(Govern::PolicyEngine::OrganizationSettingsDriftCheckService).to receive(:new)
        .with(organization: organization, govern_policy_id: nil).and_call_original

      worker.perform(organization.id)

      expect(described_class.full_run_lease(organization.id).exists?).to be(false)
    end

    it 'releases the lease on a full run the feature flag was turned off for' do
      stub_feature_flags(policy_store_settings_drift_check: false)

      worker.perform(organization.id)

      expect(described_class.full_run_lease(organization.id).exists?).to be(false)
    end
  end

  it 'does nothing unless the organization exists, the experiment is available to it and the flag is enabled for it' do
    other_organization = create(:organization)

    expect(Govern::PolicyEngine::OrganizationSettingsDriftCheckService).not_to receive(:new)

    worker.perform(non_existing_record_id)

    stub_feature_flags(security_policies_v2: other_organization)
    worker.perform(organization.id)

    stub_feature_flags(security_policies_v2: true, policy_store_settings_drift_check: other_organization)
    worker.perform(organization.id)
  end
end
