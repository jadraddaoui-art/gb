# frozen_string_literal: true

require 'spec_helper'

RSpec.describe ArtifactRegistry::ResourceAssigneeIdsService, feature_category: :artifact_registry do
  let_it_be(:organization) { create(:organization) }
  let_it_be(:current_user) { create(:user, organization: organization) }
  let_it_be(:assignee) { create(:user, organization: organization) }
  let_it_be(:other_assignee) { create(:user, organization: organization) }

  let(:resource_id) { Gitlab::Utils.uuid_v7 }
  let(:lookup) { instance_double(::ArtifactRegistry::LookupRoleAssignmentsService) }

  subject(:execute) do
    described_class.new(current_user: current_user, organization: organization, resource_id: resource_id).execute
  end

  def assignment(local_id)
    identity = local_id && ::Gitlab::Iam::Relationships::V1::Identity.new(local_id: local_id.to_s)

    ::Gitlab::Iam::Relationships::V1::Relationship.new(
      subject: ::Gitlab::Iam::Relationships::V1::Subject.new(identity: identity)
    )
  end

  def page(local_ids, next_page_token: '')
    ServiceResponse.success(
      payload: { role_assignments: local_ids.map { |id| assignment(id) }, next_page_token: next_page_token }
    )
  end

  def stub_lookup(*responses)
    allow(::ArtifactRegistry::LookupRoleAssignmentsService).to receive(:new).and_return(lookup)
    allow(lookup).to receive(:execute).and_return(*responses)
  end

  it 'keeps the IAM reads of every page within the GraphQL request timeout' do
    expect(described_class::MAX_PAGES * described_class::READ_TIMEOUT_SECONDS)
      .to be < Gitlab.config.gitlab.graphql_timeout
  end

  it 'reads every direct role on the resource with the page-load deadline' do
    expect(::ArtifactRegistry::LookupRoleAssignmentsService).to receive(:new).with(
      current_user: current_user,
      organization: organization,
      resource_ids: [resource_id],
      page_size: described_class::PAGE_SIZE,
      timeout: described_class::READ_TIMEOUT_SECONDS
    ).and_return(lookup)
    expect(lookup).to receive(:execute).with(page_after: nil).and_return(page([assignee.id]))

    expect(execute).to be_success
    expect(execute.payload).to eq(assignee_ids: [assignee.id])
  end

  it 'returns each user once and skips assignments without a user identity' do
    response = page([assignee.id, assignee.id, nil, ''])
    response.payload[:role_assignments] << ::Gitlab::Iam::Relationships::V1::Relationship.new
    stub_lookup(response)

    expect(execute.payload).to eq(assignee_ids: [assignee.id])
  end

  it 'reads every page through one lookup, following the page token', :aggregate_failures do
    allow(::ArtifactRegistry::LookupRoleAssignmentsService).to receive(:new).and_return(lookup)
    expect(lookup).to receive(:execute).with(page_after: nil).ordered
      .and_return(page([assignee.id], next_page_token: 'next'))
    expect(lookup).to receive(:execute).with(page_after: 'next').ordered.and_return(page([other_assignee.id]))

    expect(execute.payload[:assignee_ids]).to contain_exactly(assignee.id, other_assignee.id)
    expect(::ArtifactRegistry::LookupRoleAssignmentsService).to have_received(:new).once
  end

  it 'fails with :limit_exceeded past the page limit rather than answer with a partial list', :aggregate_failures do
    stub_lookup(*Array.new(described_class::MAX_PAGES) { page([assignee.id], next_page_token: 'next') })

    expect(execute).to be_error
    expect(execute.reason).to eq(:limit_exceeded)
    expect(execute.payload).to be_empty
    expect(lookup).to have_received(:execute).exactly(described_class::MAX_PAGES).times
  end

  it 'succeeds when the last page within the limit has no next page', :aggregate_failures do
    pages = Array.new(described_class::MAX_PAGES - 1) { page([assignee.id], next_page_token: 'next') }
    stub_lookup(*pages, page([other_assignee.id]))

    expect(execute).to be_success
    expect(execute.payload[:assignee_ids]).to contain_exactly(assignee.id, other_assignee.id)
    expect(lookup).to have_received(:execute).exactly(described_class::MAX_PAGES).times
  end

  it 'passes an IAM failure through with its reason' do
    stub_lookup(ServiceResponse.error(message: 'denied', reason: :permission_denied))

    expect(execute).to be_error
    expect(execute).to have_attributes(message: 'denied', reason: :permission_denied)
  end

  it 'fails rather than answer with the pages read before an IAM failure', :aggregate_failures do
    stub_lookup(
      page([assignee.id], next_page_token: 'next'),
      ServiceResponse.error(message: 'unavailable', reason: :unavailable)
    )

    expect(execute).to be_error
    expect(execute.reason).to eq(:unavailable)
    expect(execute.payload).to be_empty
  end
end
