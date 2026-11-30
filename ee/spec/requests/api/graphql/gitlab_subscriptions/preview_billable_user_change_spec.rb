# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Query.gitlabSubscriptionsPreviewBillableUserChange', :saas, feature_category: :subscription_management do
  include GraphqlHelpers

  let_it_be(:current_user) { create(:user) }
  let_it_be(:other_user_id) { create(:user).id }
  let_it_be(:fields) { 'willIncreaseOverage newBillableUserCount seatsInSubscription' }
  let_it_be(:base_args) { { role: :DEVELOPER } }

  before do
    allow(GitlabSubscriptions::Reconciliations::CheckSeatUsageAlertsEligibilityService).to receive(:new).and_return(
      instance_double(GitlabSubscriptions::Reconciliations::CheckSeatUsageAlertsEligibilityService, execute: false)
    )
  end

  shared_examples 'preview billable user change' do
    context 'when project_or_group does not exist' do
      let(:full_path) { 'non_existent_path' }
      let(:args) { base_args.merge(add_user_ids: [other_user_id]) }

      it 'returns nil' do
        post_graphql(query, current_user: current_user)

        expect(subject).to be_nil
      end
    end

    context 'when project_or_group exists' do
      context 'when current_user has access to project_or_group' do
        before do
          project_or_group.root_ancestor.add_owner(current_user)
        end

        context 'with add_group_id' do
          let(:add_group) { create(:group) }
          let(:args) { base_args.merge(add_group_id: add_group.id) }

          it 'returns successfully' do
            post_graphql(query, current_user: current_user)

            expect(subject).to eq(
              {
                'willIncreaseOverage' => false,
                'newBillableUserCount' => 1,
                'seatsInSubscription' => 0
              }
            )
          end
        end

        context 'with add_user_emails' do
          let(:args) { base_args.merge(add_user_emails: ['foo@example.com']) }

          it 'returns successfully' do
            post_graphql(query, current_user: current_user)

            expect(subject).to eq(
              {
                'willIncreaseOverage' => false,
                'newBillableUserCount' => 2,
                'seatsInSubscription' => 0
              }
            )
          end
        end

        context 'with add_user_ids' do
          let(:args) { base_args.merge(add_user_ids: [other_user_id]) }

          it 'returns successfully' do
            post_graphql(query, current_user: current_user)

            expect(subject).to eq(
              {
                'willIncreaseOverage' => false,
                'newBillableUserCount' => 2,
                'seatsInSubscription' => 0
              }
            )
          end
        end

        context 'with elevating custom role' do
          let(:member_role) do
            create(:member_role, :guest, namespace: project_or_group.root_ancestor, read_vulnerability: true)
          end

          let(:args) { base_args.merge(add_user_ids: [other_user_id], member_role_id: member_role.id) }

          it 'returns successfully' do
            post_graphql(query, current_user: current_user)

            expect(subject).to eq(
              {
                'willIncreaseOverage' => false,
                'newBillableUserCount' => 2,
                'seatsInSubscription' => 0
              }
            )
          end
        end

        context 'with rate limiting', :clean_gitlab_redis_rate_limiting, :request_store do
          let(:args) { base_args.merge(add_user_ids: [other_user_id]) }
          let(:rate_limit_key) { :gitlab_subscriptions_preview_billable_user_change }
          let(:limit) { Gitlab::ApplicationRateLimiter::LabkitAdapter::SupportedRateLimits.limit_for(rate_limit_key) }

          before do
            stub_application_setting(preview_billable_user_change_limit: 60)
          end

          def exhaust_rate_limit(user)
            Gitlab::ApplicationRateLimiter.throttled?(rate_limit_key, scope: { user: user }, cost: limit)
          end

          it 'returns an error once the limit is exceeded' do
            exhaust_rate_limit(current_user)

            post_graphql(query, current_user: current_user)

            expect(graphql_errors).to contain_exactly(
              a_hash_including(
                'message' => Gitlab::ApplicationRateLimiter.throttled_error_message,
                'extensions' => a_hash_including('error_type' => 'rate_limited')
              )
            )
          end

          it 'does not throttle another user' do
            exhaust_rate_limit(create(:user))

            post_graphql(query, current_user: current_user)

            expect(graphql_errors).to be_blank
          end

          it 'rejects users without access before checking the rate limit' do
            guest = create(:user)
            project_or_group.add_guest(guest)
            exhaust_rate_limit(guest)

            post_graphql(query, current_user: guest)

            expect(graphql_errors).to contain_exactly(
              a_hash_including('message' => a_string_matching("you don't have permission"))
            )
          end

          context 'when enforcement is disabled' do
            before do
              stub_feature_flags(preview_billable_user_change_rate_limit: false)
            end

            it 'does not block requests over the limit' do
              exhaust_rate_limit(current_user)

              post_graphql(query, current_user: current_user)

              expect(graphql_errors).to be_blank
            end
          end
        end

        context 'when missing all add_* arguments' do
          let(:args) { base_args }

          it 'returns error' do
            post_graphql(query, current_user: current_user)

            expect_graphql_errors_to_include(
              'Must provide "addUserIds", "addUserEmails" or "addGroupId" argument'
            )
          end
        end
      end

      context 'when current_user does not have access to project_or_group' do
        let(:args) { base_args.merge(add_user_ids: [other_user_id]) }

        it 'returns error' do
          post_graphql(query, current_user: current_user)

          expect_graphql_errors_to_include("you don't have permission")
        end
      end
    end
  end

  context 'with group query' do
    let(:query) do
      graphql_query_for(
        'group',
        { 'fullPath' => full_path },
        query_graphql_field('gitlabSubscriptionsPreviewBillableUserChange', args, fields)
      )
    end

    let_it_be(:project_or_group) { create(:group) }
    let_it_be(:full_path) { project_or_group.full_path }

    subject { graphql_data.dig('group', 'gitlabSubscriptionsPreviewBillableUserChange') }

    it_behaves_like 'preview billable user change'
  end

  context 'with project query' do
    let(:query) do
      graphql_query_for(
        'project',
        { 'fullPath' => full_path },
        query_graphql_field('gitlabSubscriptionsPreviewBillableUserChange', args, fields)
      )
    end

    let_it_be(:project_or_group) { create(:project, :in_subgroup) }
    let_it_be(:full_path) { project_or_group.full_path }

    before do
      project_or_group.add_guest(current_user)
    end

    subject { graphql_data.dig('project', 'gitlabSubscriptionsPreviewBillableUserChange') }

    it_behaves_like 'preview billable user change'
  end
end
