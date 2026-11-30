# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Resolvers::ArtifactRegistry::AssignableUsersResolver, feature_category: :artifact_registry do
  include GraphqlHelpers
  using RSpec::Parameterized::TableSyntax

  let_it_be(:organization) { create(:organization) }
  let_it_be(:organization_owner) { create(:organization_owner, organization: organization) }
  let_it_be(:assigned_user) { create(:user, organizations: [], name: 'Searchable Assigned') }
  let_it_be(:assigned_organization_user) do
    create(:organization_user, organization: organization, user: assigned_user)
  end

  let_it_be(:free_user) { create(:user, organizations: [], name: 'Searchable Free') }
  let_it_be(:free_organization_user) { create(:organization_user, organization: organization, user: free_user) }

  let(:current_user) { organization_owner.user }
  let(:repository_id) { Gitlab::Utils.uuid_v7 }
  let(:repository) { ArtifactRegistry::Repository.new('id' => repository_id, 'name' => 'maven-releases') }
  let(:presented_repository) { ArtifactRegistry::RepositoryPresenter.new(repository, organization: organization) }
  let(:service_response) { ServiceResponse.success(payload: { assignee_ids: [assigned_user.id] }) }
  let(:args) { { search: 'searchable' } }

  before do
    allow_next_instance_of(::ArtifactRegistry::ResourceAssigneeIdsService) do |service|
      allow(service).to receive(:execute).and_return(service_response)
    end
  end

  subject(:result) do
    resolve(described_class, obj: presented_repository, args: args, ctx: { current_user: current_user })
  end

  it 'requires the search argument' do
    expect(described_class.arguments['search'].type).to be_non_null
  end

  it 'returns the matching organization users who hold no direct role on the repository' do
    expect(result.items).to contain_exactly(free_organization_user)
  end

  context 'when the fields of the nodes are selected' do
    subject(:result) do
      resolve(described_class, obj: presented_repository, args: args, lookahead: positive_lookahead,
        ctx: { current_user: current_user })
    end

    it 'preloads what the organization user and the inherited role read', :aggregate_failures do
      organization_user = result.items.first

      expect(organization_user.association(:user)).to be_loaded
      expect(organization_user.association(:organization)).to be_loaded
    end
  end

  it 'reads the direct assignees of the repository through the organization the presenter carries' do
    expect(::ArtifactRegistry::ResourceAssigneeIdsService).to receive(:new)
      .with(current_user: current_user, organization: organization, resource_id: repository_id)
      .and_return(instance_double(::ArtifactRegistry::ResourceAssigneeIdsService, execute: service_response))

    result
  end

  it 'checks the rate limit before reading from IAM' do
    expect(::Gitlab::ApplicationRateLimiter).to receive(:throttled?)
      .with(:autocomplete_users, scope: { user: current_user }).and_return(true)
    expect(::ArtifactRegistry::ResourceAssigneeIdsService).not_to receive(:new)

    expect_graphql_error_to_be_created(Gitlab::Graphql::Errors::ResourceNotAvailable) { result }
  end

  context 'when the user cannot read the organization users' do
    let(:current_user) { free_user }

    it 'raises before reading from IAM' do
      expect(::ArtifactRegistry::ResourceAssigneeIdsService).not_to receive(:new)

      expect_graphql_error_to_be_created(Gitlab::Graphql::Errors::ResourceNotAvailable) { result }
    end
  end

  context 'when the assignees cannot be read' do
    let(:service_response) { ServiceResponse.error(message: 'lookup failed', reason: reason) }

    where(:reason, :code) do
      :permission_denied | 'denied'
      :not_found         | 'denied'
      :signed_out        | 'denied'
      :unavailable       | 'unavailable'
      :timeout           | 'unavailable'
      :unauthenticated   | 'unavailable'
      :invalid_request   | 'invalid_request'
      :limit_exceeded    | 'limit_exceeded'
      :something_else    | 'unknown'
    end

    with_them do
      it 'raises with the mapped code and no list', :aggregate_failures do
        expect(result).to be_a(Gitlab::Graphql::Errors::ResourceNotAvailable)
        expect(result.message).to eq('lookup failed')
        expect(result.extensions).to eq(code: code)
      end
    end
  end
end
