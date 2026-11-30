# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Workforce::SyncHierarchiesWorker, feature_category: :value_stream_management do
  let_it_be(:group) { create(:group) }
  let_it_be(:integration) { create(:workday_integration, group: group) }

  let(:worker) { described_class.new }

  before do
    stub_licensed_features(workforce_hierarchies: true)
  end

  it_behaves_like 'an idempotent worker' do
    let(:job_args) { [integration.id] }

    it 'creates one hierarchy for the tenant' do
      perform_idempotent_work

      expect(Workforce::Hierarchy.where(integration: integration).count).to eq(1)
    end
  end

  it 'logs the hierarchy it synced' do
    expect(worker).to receive(:log_extra_metadata_on_done).with(:workforce_hierarchy_id, kind_of(Integer))

    worker.perform(integration.id)
  end

  it 'logs why it skipped a sync' do
    stub_feature_flags(workday_integration: false)

    expect(worker).to receive(:log_extra_metadata_on_done).with(:skipped, :unavailable)

    worker.perform(integration.id)
  end

  it 'keeps one sync per tenant queued or running, and runs once more after a trigger during a sync' do
    expect(described_class.get_deduplicate_strategy).to eq(:until_executed)
    expect(described_class.get_deduplication_options).to include(if_deduplicated: :reschedule_once)
  end

  it 'does nothing when the integration no longer exists' do
    expect(Workforce::Sync::TenantSyncService).not_to receive(:new)

    worker.perform(non_existing_record_id)
  end
end
