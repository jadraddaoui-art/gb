# frozen_string_literal: true

module Types
  module ArtifactRegistry
    class VersionType < BaseObject
      graphql_name 'ArtifactRegistryVersion'
      description 'Version of a package in an Artifact Registry repository (Maven and npm).'

      # Never evaluated: the repository field's `skip_type_authorization` empties this first, and a
      # bare version (no presenter) has no policy, so dropping the skip would raise rather than
      # authorize. Declared so the type still states what authorizes it.
      authorize :read_artifact_registry

      include ::ArtifactRegistry::ExposesElementId
      include ::ArtifactRegistry::ExposesPublishAttribution

      exposes_element_id noun: 'version', milestone: '19.4'
      exposes_publish_attribution noun: 'version', milestone: '19.4'

      # A version owns no group or project to scope a token against.
      authorize_granular_token skip_reason: :parent_authorizes

      field :version, GraphQL::Types::String,
        null: false,
        experiment: { milestone: '19.4' },
        description: 'Version string of the package.'

      field :dist_tags, [GraphQL::Types::String],
        null: false,
        experiment: { milestone: '19.4' },
        description: 'Names of the npm dist-tags bound to the version, in ascending name order. ' \
          'Empty for Maven versions.'

      field :created_at, ::Types::TimeType,
        null: true,
        experiment: { milestone: '19.4' },
        description: 'Timestamp the version was published. Null when Artifact Registry stored none.'

      field :size_bytes, GraphQL::Types::BigInt,
        null: true,
        method: :size,
        experiment: { milestone: '19.4' },
        description: 'Stored size of the version in bytes. Null for a Maven version until ' \
          'Artifact Registry serializes the column, and on a remote repository.'
    end
  end
end
