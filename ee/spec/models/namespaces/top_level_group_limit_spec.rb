# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::TopLevelGroupLimit, :saas_enforce_top_level_group_limits,
  time_travel_to: User::FREE_USER_TOP_LEVEL_GROUP_LIMIT_FROM_DATE + 1.day, feature_category: :groups_and_projects do
  let(:human) { create(:user) }
  let(:provisioning_group) { create(:group) }
  let(:service_account) { create(:service_account, created_by: human, provisioned_by_group: provisioning_group) }
  let(:new_group) { build_stubbed(:group) }

  subject(:limit) { described_class.new(user) }

  def reach_limit(owner)
    create_list(:group, User::FREE_USER_TOP_LEVEL_GROUP_LIMIT, creator: owner)
  end

  def created_count(owner)
    AntiAbuse::UserMetadata.metric(owner.id, :top_level_groups_created_count)
  end

  context 'when the user is human' do
    let(:user) { human }

    it 'is exceeded when the user has reached the limit' do
      reach_limit(human)

      expect(limit.exceeded?).to be(true)
    end

    it 'is not exceeded when the user is below the limit' do
      expect(limit.exceeded?).to be(false)
    end

    it 'records the creation for the user' do
      expect { limit.record_creation!(new_group) }.to change { created_count(human) }.from(nil).to(1)
    end
  end

  context 'when the user is a service account provisioned by a group' do
    let(:user) { service_account }

    it 'is exceeded when the human who created it has reached the limit' do
      reach_limit(human)

      expect(limit.exceeded?).to be(true)
    end

    it 'is not exceeded when only the service account has reached the limit' do
      reach_limit(service_account)

      expect(limit.exceeded?).to be(false)
    end

    it 'records the creation for the human who created it' do
      expect { limit.record_creation!(new_group) }
        .to change { created_count(human) }.from(nil).to(1)
        .and not_change { created_count(service_account) }
    end
  end

  context 'when the user is a service account provisioned by a project' do
    let(:user) { create(:service_account, created_by: human, provisioned_by_project: create(:project)) }

    it 'records the creation for the human who created it' do
      expect { limit.record_creation!(new_group) }.to change { created_count(human) }.from(nil).to(1)
    end
  end

  context 'when the limit does not apply to the user being charged' do
    let(:user) { human }

    it 'does not record the creation when not on SaaS' do
      stub_saas_features(enforce_top_level_group_limits: false)

      expect { limit.record_creation!(new_group) }.not_to change { created_count(human) }
    end

    it 'does not record the creation when the user is exempt' do
      create(:user_custom_attribute, user: human, key: UserCustomAttribute::TOP_LEVEL_GROUP_LIMIT_EXEMPT,
        value: 'true')

      expect { limit.record_creation!(new_group) }.not_to change { created_count(human) }
    end

    it 'records the creation when the user is exempt but already has a stored count' do
      create(:user_custom_attribute, user: human, key: UserCustomAttribute::TOP_LEVEL_GROUP_LIMIT_EXEMPT,
        value: 'true')
      AntiAbuse::UserMetadata.initialize_metric(human.id, :top_level_groups_created_count, 0)

      expect { limit.record_creation!(new_group) }.to change { created_count(human) }.from(0).to(1)
    end
  end

  context 'when the service account was created by another service account' do
    let(:user) { create(:service_account, created_by: service_account, provisioned_by_group: provisioning_group) }

    it 'is exceeded when the human at the start of the chain has reached the limit' do
      reach_limit(human)

      expect(limit.exceeded?).to be(true)
    end

    it 'records the creation for the human at the start of the chain' do
      expect { limit.record_creation!(new_group) }.to change { created_count(human) }.from(nil).to(1)
    end

    context 'when the chain is longer than the maximum depth' do
      before do
        stub_const("#{described_class}::MAX_CREATOR_DEPTH", 1)
      end

      it 'is exceeded' do
        expect(limit.exceeded?).to be(true)
      end
    end
  end

  context 'when the human who created the service account no longer exists' do
    let(:user) { create(:service_account, provisioned_by_group: provisioning_group) }

    it 'is exceeded' do
      expect(limit.exceeded?).to be(true)
    end

    context 'when not on SaaS' do
      before do
        stub_saas_features(enforce_top_level_group_limits: false)
      end

      it 'is not exceeded' do
        expect(limit.exceeded?).to be(false)
      end
    end

    context 'when the enforce_top_level_group_limits feature flag is disabled' do
      before do
        stub_feature_flags(enforce_top_level_group_limits: false)
      end

      it 'is not exceeded' do
        expect(limit.exceeded?).to be(false)
      end
    end

    context 'when the service account is exempt from the limit' do
      before do
        create(:user_custom_attribute, user: user, key: UserCustomAttribute::TOP_LEVEL_GROUP_LIMIT_EXEMPT,
          value: 'true')
      end

      it 'is not exceeded' do
        expect(limit.exceeded?).to be(false)
      end
    end

    it 'does not record the creation' do
      expect { limit.record_creation!(new_group) }.not_to change { created_count(user) }
    end
  end

  context 'when the human who created the service account is banned' do
    let(:user) { service_account }

    before do
      human.ban!
    end

    it 'is exceeded' do
      expect(limit.exceeded?).to be(true)
    end
  end

  context 'when the user is an instance-level service account' do
    let(:user) { create(:service_account, created_by: human) }

    it 'is not exceeded when only its creator has reached the limit' do
      reach_limit(human)

      expect(limit.exceeded?).to be(false)
    end

    it 'records the creation for the service account' do
      expect { limit.record_creation!(new_group) }.to change { created_count(user) }.from(nil).to(1)
    end
  end

  context 'when the top_level_group_creation_tracking feature flag is disabled' do
    let(:user) { service_account }

    before do
      stub_feature_flags(top_level_group_creation_tracking: false)
    end

    it { expect(described_class).not_to be_enabled }

    it 'checks the service account itself' do
      reach_limit(human)
      expect(limit.exceeded?).to be(false)

      reach_limit(service_account)
      expect(limit.exceeded?).to be(true)
    end

    it 'does not record the creation' do
      expect { limit.record_creation!(new_group) }
        .to not_change { created_count(human) }
        .and not_change { created_count(service_account) }
    end
  end
end
