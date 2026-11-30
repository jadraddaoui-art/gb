# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Types::Vulnerabilities::AuthorizationFilterEnum, feature_category: :vulnerability_management do
  specify { expect(described_class.graphql_name).to eq('VulnerabilityAuthorizationFilter') }

  specify { expect(described_class.values.keys).to match_array(%w[ELEVATED STANDARD UNKNOWN]) }
end
