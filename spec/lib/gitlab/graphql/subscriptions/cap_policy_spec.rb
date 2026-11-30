# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::Graphql::Subscriptions::CapPolicy, feature_category: :api do
  describe '.new' do
    it 'rejects limits that are not positive integers', :aggregate_failures do
      [[0, 5], [5, -1], ['5', 5]].each do |per_scope, per_user|
        expect { described_class.new(per_scope: per_scope, per_user: per_user, enabled_for: ->(_user) { true }) }
          .to raise_error(ArgumentError)
      end
    end

    it 'keeps the limits' do
      policy = described_class.new(per_scope: 2, per_user: 5, enabled_for: ->(_user) { true })

      expect(policy).to have_attributes(per_scope: 2, per_user: 5)
    end
  end

  describe '#enabled_for?' do
    let(:user) { build_stubbed(:user) }

    subject(:policy) do
      described_class.new(per_scope: 2, per_user: 5, enabled_for: ->(candidate) { candidate == user })
    end

    it 'asks the declared check for the user', :aggregate_failures do
      expect(policy.enabled_for?(user)).to be(true)
      expect(policy.enabled_for?(build_stubbed(:user))).to be(false)
    end
  end
end
