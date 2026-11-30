# frozen_string_literal: true

module ArtifactRegistry
  # Reads the ids of every user holding a direct role on one Artifact Registry
  # resource. Fails rather than answer with a partial list: a member left in by
  # mistake would have their role silently replaced by a grant.
  class ResourceAssigneeIdsService
    PAGE_SIZE = LookupRoleAssignmentsService::MAX_PAGE_SIZE
    MAX_PAGES = 5
    # Runs in Puma, so every IAM call gets the page-load deadline.
    READ_TIMEOUT_SECONDS = BaseService::READ_TIMEOUT_SECONDS

    def initialize(current_user:, organization:, resource_id:)
      @current_user = current_user
      @organization = organization
      @resource_id = resource_id
    end

    # @return [ServiceResponse] on success, the payload holds the user ids as assignee_ids
    def execute
      ids = Set.new
      page_token = nil
      lookup = LookupRoleAssignmentsService.new(
        current_user: current_user,
        organization: organization,
        resource_ids: [resource_id],
        page_size: PAGE_SIZE,
        timeout: READ_TIMEOUT_SECONDS
      )

      MAX_PAGES.times do
        result = lookup.execute(page_after: page_token)

        return result if result.error?

        result.payload[:role_assignments].each do |assignment|
          local_id = assignment.subject&.identity&.local_id
          ids << local_id.to_i if local_id.present?
        end

        page_token = result.payload[:next_page_token]
        return ServiceResponse.success(payload: { assignee_ids: ids.to_a }) if page_token.blank?
      end

      ServiceResponse.error(
        message: s_('ArtifactRegistry|The resource has too many direct role assignments to read.'),
        reason: :limit_exceeded
      )
    end

    private

    attr_reader :current_user, :organization, :resource_id
  end
end
