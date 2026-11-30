# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Users::PersonalAgents, feature_category: :permissions do
  describe '.agent?' do
    let_it_be(:owner) { create(:user) }

    it 'is true for a service account with an owner' do
      agent = create(:user, :service_account)
      agent.user_detail.update!(provisioned_by_user: owner)

      expect(described_class.agent?(agent)).to be(true)
    end

    it 'is false for a service account without an owner' do
      expect(described_class.agent?(create(:user, :service_account))).to be(false)
    end

    it 'is false for a human user' do
      expect(described_class.agent?(owner)).to be(false)
    end

    it 'is false for no user' do
      expect(described_class.agent?(nil)).to be(false)
    end
  end
end
