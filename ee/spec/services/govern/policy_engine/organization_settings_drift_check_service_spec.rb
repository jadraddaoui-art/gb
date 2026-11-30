# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Govern::PolicyEngine::OrganizationSettingsDriftCheckService, feature_category: :security_policy_management do
  let_it_be(:organization) { create(:organization) }

  it 'succeeds and does nothing until the run lands' do
    expect(described_class.new(organization: organization, govern_policy_id: 7).execute).to be_success
  end
end
