# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Workforce::Sync::TenantSyncService, feature_category: :value_stream_management do
  let_it_be(:group) { create(:group) }
  let_it_be_with_reload(:integration) { create(:workday_integration, group: group) }

  subject(:execute) { described_class.new(integration).execute }

  before do
    stub_licensed_features(workforce_hierarchies: true)
  end

  it 'creates the hierarchy of the tenant on the first sync' do
    expect { execute }.to change { Workforce::Hierarchy.count }.by(1)

    hierarchy = execute.payload[:hierarchy]

    expect(execute).to be_success
    expect(hierarchy).to have_attributes(integration: integration, group: group)
    expect(hierarchy).to be_last_sync_status_never_run
  end

  it 'reuses the hierarchy on later syncs' do
    hierarchy = execute.payload[:hierarchy]

    expect { described_class.new(integration).execute }.not_to change { Workforce::Hierarchy.count }
    expect(described_class.new(integration).execute.payload[:hierarchy]).to eq(hierarchy)
  end

  shared_examples 'an unavailable integration' do
    it 'does nothing' do
      expect { execute }.not_to change { Workforce::Hierarchy.count }
      expect(execute.reason).to eq(:unavailable)
    end
  end

  context 'when the integration is inactive' do
    before do
      integration.update!(active: false)
    end

    it_behaves_like 'an unavailable integration'
  end

  context 'when the feature flag is disabled' do
    before do
      stub_feature_flags(workday_integration: false)
    end

    it_behaves_like 'an unavailable integration'
  end

  context 'when the licensed feature is not available' do
    before do
      stub_licensed_features(workforce_hierarchies: false)
    end

    it_behaves_like 'an unavailable integration'
  end
end
