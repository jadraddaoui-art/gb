# frozen_string_literal: true

module Security
  module DependencyFirewall
    class FetchPackageMaliciousService
      def initialize(name:, purl_type:, version:)
        @name = name
        @purl_type = purl_type
        @version = version
      end

      # @return [Array<Hash{Symbol => PackageMetadata::MalwareAdvisory}>] one `{ advisory: }` per match
      def execute
        PackageMetadata::MalwareAdvisoriesFinder
          .new(name: name, purl_type: purl_type, version: version)
          .execute
          .map { |affected_package| { advisory: affected_package.malware_advisory } }
      end

      private

      attr_reader :name, :purl_type, :version
    end
  end
end
