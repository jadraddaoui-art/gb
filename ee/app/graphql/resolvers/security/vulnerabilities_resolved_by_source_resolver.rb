# frozen_string_literal: true

module Resolvers
  module Security
    class VulnerabilitiesResolvedBySourceResolver < VulnerabilitiesBaseResolver
      include Gitlab::Graphql::Authorize::AuthorizeResource

      type [::Types::Security::VulnerabilitiesResolvedBySourceType], null: true

      authorize :read_security_resource

      argument :start_date, GraphQL::Types::ISO8601Date,
        required: true,
        description: 'Start date of the time range (inclusive).'

      argument :end_date, GraphQL::Types::ISO8601Date,
        required: true,
        description: 'End date of the time range (inclusive).'

      # Returns nil until https://gitlab.com/gitlab-org/gitlab/-/work_items/638027 adds the aggregation.
      def resolve(start_date:, end_date:)
        return unless Feature.enabled?(:security_dashboard_resolved_by_source_chart, object || current_user)

        authorize!(object) unless resolve_vulnerabilities_for_instance_security_dashboard?
        validate_advanced_vuln_management!
        validate_date_range!(start_date, end_date)

        nil
      end

      private

      def validate_date_range!(start_date, end_date)
        return unless start_date > end_date

        raise Gitlab::Graphql::Errors::ArgumentError, 'start date cannot be after end date'
      end
    end
  end
end
