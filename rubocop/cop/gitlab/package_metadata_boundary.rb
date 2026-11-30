# frozen_string_literal: true

module RuboCop
  module Cop
    module Gitlab
      # Flags every reference to a PackageMetadata (PMDB) constant from outside the PMDB namespace,
      # `PackageMetadata::API` included, so each new caller gets a review. Existing callers are
      # listed under `Exclude` in `.rubocop.yml`. A stopgap until Packwerk covers the boundary.
      #
      # @example
      #   # bad
      #   # In a file outside PMDB that is not listed under `Exclude`
      #   PackageMetadata::CveEnrichment.by_cves(cves)
      #   belongs_to :cve_enrichment, class_name: 'PackageMetadata::CveEnrichment'
      #
      #   # good
      #   # In a reviewed caller listed under `Exclude`
      #   PackageMetadata::API.package_versions(keys)
      class PackageMetadataBoundary < RuboCop::Cop::Base
        MSG = '`PackageMetadata::%<name>s` referenced outside PMDB. A new caller needs PMDB review and ' \
          'an `Exclude` entry in `.rubocop.yml`. See https://gitlab.com/groups/gitlab-org/-/work_items/24331'

        CLASS_NAME = /\A(?:::)?PackageMetadata::([A-Z]\w*)(?:::[A-Z]\w*)*\z/

        # @!method package_metadata_constant(node)
        def_node_matcher :package_metadata_constant, <<~PATTERN
          (const (const {nil? (cbase)} :PackageMetadata) $_)
        PATTERN

        # @param node [RuboCop::AST::ConstNode]
        # @return [void]
        def on_const(node)
          name = package_metadata_constant(node)
          return unless name

          add_offense(node, message: format(MSG, name: name))

          nil
        end

        # @param node [RuboCop::AST::StrNode]
        # @return [void]
        # @note Association `class_name:` strings bypass the constant check.
        def on_str(node)
          return unless node.value.valid_encoding?

          match = CLASS_NAME.match(node.value)
          return unless match

          add_offense(node, message: format(MSG, name: match[1]))

          nil
        end
      end
    end
  end
end
