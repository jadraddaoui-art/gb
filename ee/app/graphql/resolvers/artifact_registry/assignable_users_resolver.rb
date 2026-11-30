# frozen_string_literal: true

module Resolvers
  module ArtifactRegistry
    # Searches the organization's users who hold no direct role on the
    # repository.
    class AssignableUsersResolver < ::Resolvers::BaseResolver
      include ::Gitlab::Graphql::Authorize::AuthorizeResource
      include ::ArtifactRegistry::MapsLookupErrors
      include ::Organizations::ChecksUserAutocompleteRateLimit
      include LooksAhead

      extension ::Gitlab::Graphql::Limit::FieldCallCount, limit: 1

      type ::Types::ArtifactRegistry::AssignableUserType.connection_type, null: true

      authorize :read_organization_user

      argument :search, GraphQL::Types::String,
        required: true,
        description: 'Search query for the name, username, or public email of the user. ' \
          'Must not be blank. Partial matches require at least 3 characters.'

      def resolve_with_lookahead(search:)
        raise ::Gitlab::Graphql::Errors::ArgumentError, '`search` must not be blank.' if search.blank?

        authorize!(organization)
        check_search_rate_limit!(search)

        result = ::ArtifactRegistry::ResourceAssigneeIdsService.new(
          current_user: current_user,
          organization: organization,
          resource_id: repository.id
        ).execute

        raise_lookup_error!(result) if result.error?

        apply_lookahead(organization_users(search, result.payload[:assignee_ids]))
      end

      private

      def repository
        @object
      end

      def organization
        repository.organization
      end

      def organization_users(search, exclude_user_ids)
        ::Organizations::OrganizationUsersFinder
          .new(organization: organization, current_user: current_user, search: search,
            exclude_user_ids: exclude_user_ids)
          .execute
      end

      def preloads
        {
          user: [:user],
          inherited_role: [:organization]
        }
      end
    end
  end
end
