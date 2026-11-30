# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Types::Vulnerabilities::AuthenticationFilterEnum, feature_category: :vulnerability_management do
  specify { expect(described_class.graphql_name).to eq('VulnerabilityAuthenticationFilter') }

  specify { expect(described_class.values.keys).to match_array(%w[REQUIRED NOT_REQUIRED UNKNOWN]) }
end
