# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Querying package metadata advisories', feature_category: :software_composition_analysis do
  include GraphqlHelpers

  let_it_be(:user) { create(:user) }
  let_it_be(:advisory) do
    create(:pm_advisory, identifiers: [
      { type: 'CVE', name: 'CVE-2026-1234', value: 'CVE-2026-1234', url: 'https://example.com/cve' }
    ])
  end

  let(:fields) { 'advisoryXid identifiers { type name value url }' }

  before do
    stub_feature_flags(pm_advisory_graphql: true)
    stub_licensed_features(dependency_scanning: true)
  end

  describe 'packageMetadataAdvisory' do
    let(:query) { graphql_query_for(:package_metadata_advisory, { identifier: 'CVE-2026-1234' }, fields) }

    it 'returns the advisory and its identifiers' do
      post_graphql(query, current_user: user)

      expect(graphql_data_at(:package_metadata_advisory, :advisory_xid)).to eq(advisory.advisory_xid)
      expect(graphql_data_at(:package_metadata_advisory, :identifiers, :value)).to contain_exactly('CVE-2026-1234')
    end

    it_behaves_like 'authorizing granular token permissions for GraphQL', :read_metadata do
      let(:boundary_object) { :instance }
      let(:request) { post_graphql(query, token: { personal_access_token: pat }) }
    end

    it_behaves_like 'authorizing granular token permissions for GraphQL with a skipped child type', :read_metadata do
      let(:boundary_object) { :instance }
      let(:request) { post_graphql(query, token: { personal_access_token: pat }) }
      let(:skipped_data_path) { %i[package_metadata_advisory identifiers] }
    end
  end

  describe 'packageMetadataAdvisories' do
    let(:query) do
      graphql_query_for(:package_metadata_advisories, { identifiers: ['CVE-2026-1234'] }, "nodes { #{fields} }")
    end

    it 'returns the advisories' do
      post_graphql(query, current_user: user)

      expect(graphql_data_at(:package_metadata_advisories, :nodes, :advisory_xid))
        .to contain_exactly(advisory.advisory_xid)
    end

    it_behaves_like 'authorizing granular token permissions for GraphQL', :read_metadata do
      let(:boundary_object) { :instance }
      let(:request) { post_graphql(query, token: { personal_access_token: pat }) }
    end
  end
end
