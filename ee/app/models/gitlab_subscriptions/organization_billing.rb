# frozen_string_literal: true

module GitlabSubscriptions
  module OrganizationBilling
    # Billing moves to the Organization only when its nominated group belongs to it
    # and is entitled to GitLab Credits. Policies check this, so keep it fail-closed.
    def self.active?(organization)
      nominated?(organization) && organization.billing_namespace.gitlab_credits_entitled?
    end

    # The nominated group belongs to the Organization, whatever its plan. A Free
    # nominated group is how an Organization makes its first purchase.
    def self.nominated?(organization)
      return false unless ::Feature.enabled?(:organization_billing, organization)

      namespace = organization.billing_namespace
      !!namespace&.group_namespace? && namespace.organization_id == organization.id
    end

    # The nominated group when organization_billing is enabled, otherwise nil. Cached per request.
    def self.billing_namespace(organization)
      return if organization.default?

      ::Gitlab::SafeRequestStore.fetch(billing_namespace_store_key(organization.id)) do
        organization.billing_namespace if ::Feature.enabled?(:organization_billing, organization)
      end
    end

    def self.billing_namespace_store_key(organization_id)
      "organizations:#{organization_id}:billing_namespace"
    end
  end
end
