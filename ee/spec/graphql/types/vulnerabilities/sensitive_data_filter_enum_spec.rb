# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Types::Vulnerabilities::SensitiveDataFilterEnum, feature_category: :vulnerability_management do
  specify { expect(described_class.graphql_name).to eq('VulnerabilitySensitiveDataFilter') }

  specify { expect(described_class.values.keys).to match_array(%w[SENSITIVE NOT_SENSITIVE UNKNOWN]) }
end
