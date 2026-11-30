# frozen_string_literal: true

module ArtifactRegistry
  # Replaces the billing anchor Artifact Registry stores for an organization's
  # namespace with the one derived from the organization: its only top-level group.
  class ReanchorBillingAnchorService
    include ExclusiveLeaseGuard
    include Gitlab::Utils::StrongMemoize

    # Covers the namespace read with its one retry plus the POST, at the client's timeouts.
    LEASE_TIMEOUT = 5.minutes

    # The id that names no group: S33's billing anchor re-anchoring sends no re-anchor for a namespace holding it.
    PLACEHOLDER_BILLING_ENTITY_ID = 2_147_483_647

    # @param organization [Organizations::Organization]
    # @param current_user [User] the person AR records as the actor of the change
    # @param service_credential [ArtifactRegistry::ServiceCredential]
    def initialize(organization:, current_user:, service_credential:)
      @organization = organization
      @current_user = current_user
      @service_credential = service_credential
    end

    # @return [ServiceResponse]
    def execute
      return unauthorized_error unless current_user.can_admin_all_resources?
      return not_activated_error unless mapping

      billing_group = resolve_billing_group
      return billing_group unless billing_group.is_a?(::Group)

      # The endpoint is last-writer-wins, so a second run for the same namespace
      # must not interleave its read and write with this one.
      try_obtain_lease { reanchor(billing_group) } || reanchor_in_progress_error
    end

    private

    attr_reader :organization, :current_user, :service_credential

    # @note A stored pair that is absent (a replica that predates the anchor) counts as
    #   differing: the derived pair is correct, and AR answers a match with a no-op.
    # @param billing_group [Group]
    # @return [ServiceResponse]
    def reanchor(billing_group)
      namespace = client.namespace(uuid: mapping.ar_namespace_id)
      return namespace_not_found_error if namespace.nil?
      return placeholder_anchor if placeholder_anchor?(namespace)
      return already_anchored if anchored_to?(namespace, billing_group)

      logger.info(**log_base_data.merge(message: 'reanchor_billing_anchor request',
        Labkit::Fields::GL_ROOT_NAMESPACE_ID => billing_group.id))

      client.reanchor_billing_anchor(
        uuid: mapping.ar_namespace_id,
        billing_entity_type: Client::BILLING_ENTITY_TYPE_TOP_LEVEL_GROUP,
        billing_entity_id: billing_group.id,
        actor_user_id: current_user.id
      )

      ServiceResponse.success(message: 'Billing anchor re-anchored.')
    rescue Client::ApiError => e
      ServiceResponse.error(message: e.message, reason: :api_error)
    rescue Client::UnavailableError => e
      ServiceResponse.error(message: e.message, reason: :service_unavailable)
    rescue Client::AuthorizationError, Client::ConfigurationError => e
      ServiceResponse.error(message: e.message, reason: :service_misconfigured)
    end

    def placeholder_anchor?(namespace)
      namespace.billing_entity_type == Client::BILLING_ENTITY_TYPE_TOP_LEVEL_GROUP &&
        namespace.billing_entity_id == PLACEHOLDER_BILLING_ENTITY_ID
    end

    def anchored_to?(namespace, billing_group)
      namespace.billing_entity_type == Client::BILLING_ENTITY_TYPE_TOP_LEVEL_GROUP &&
        namespace.billing_entity_id == billing_group.id
    end

    def resolve_billing_group
      top_level_groups = TopLevelGroups.first_two(organization)

      case top_level_groups.length
      when 0
        ServiceResponse.error(message: 'Organization has no top-level groups.', reason: :no_billing_anchor)
      when 1
        top_level_groups.first
      else
        ServiceResponse.error(message: 'Organization has more than one top-level group.',
          reason: :multiple_billing_anchors)
      end
    end

    def mapping
      organization.artifact_registry_namespace_mapping
    end
    strong_memoize_attr :mapping

    def lease_key
      "artifact_registry:reanchor_billing_anchor:#{mapping.ar_namespace_id}"
    end

    def lease_timeout
      LEASE_TIMEOUT
    end

    def lease_taken_log_level
      :info
    end

    def placeholder_anchor
      ServiceResponse.success(message: 'Billing anchor is the instance placeholder; no re-anchor is sent.')
    end

    def already_anchored
      ServiceResponse.success(message: "Billing anchor already names the organization's only top-level group.")
    end

    def not_activated_error
      ServiceResponse.error(message: 'Artifact Registry is not activated for this organization.',
        reason: :not_activated)
    end

    def unauthorized_error
      ServiceResponse.error(message: 'The user is not an administrator.', reason: :unauthorized)
    end

    def namespace_not_found_error
      ServiceResponse.error(message: 'Artifact Registry no longer knows the mapped namespace.',
        reason: :namespace_not_found)
    end

    def reanchor_in_progress_error
      ServiceResponse.error(
        message: 'A billing anchor re-anchor is already running for this namespace. Try again later.',
        reason: :reanchor_in_progress
      )
    end

    def log_base_data
      {
        Labkit::Fields::CLASS_NAME => self.class.name,
        Labkit::Fields::GL_ORGANIZATION_ID => organization.id,
        Labkit::Fields::GL_USER_ID => current_user.id,
        ar_namespace_id: mapping.ar_namespace_id
      }
    end

    def client
      @client ||= Client.new(service_credential: service_credential)
    end

    def logger
      @logger ||= Logger.build
    end
  end
end
