# frozen_string_literal: true

module Security
  module DependencyFirewallPolicies
    class PackageVersionRule < Rule
      RANGE_CONSTRAINT = /(?:[<>]=?|=)\s*v?\d[0-9A-Za-z.+_~-]*/
      VALID_RANGE = /\A\s*#{RANGE_CONSTRAINT}(?:(?:\s*,\s*|\s+)#{RANGE_CONSTRAINT})*\s*\z/
      VALID_EXACT_VERSION = /\A[0-9A-Za-z][^\s*,]*\z/
      WILDCARD_SEGMENT = /(?:\A|[.,\s<>=])[xX](?:[.,\s]|\z)/

      # @param version [String] a denied entry's version
      # @return [Boolean] whether the entry is a range rather than an exact version
      def self.range?(version)
        version.lstrip.start_with?('<', '>', '=')
      end

      # @param range [String]
      # @return [Boolean] whether every comparison in the range is well formed
      def self.valid_range?(range)
        VALID_RANGE.match?(range) && !WILDCARD_SEGMENT.match?(range)
      end

      # @param version [String]
      # @return [Boolean] whether the version is concrete, without spaces, commas or wildcards
      def self.valid_exact_version?(version)
        VALID_EXACT_VERSION.match?(version) && !WILDCARD_SEGMENT.match?(version)
      end

      # @param dialect [String] a semver_dialects package type
      # @param range [String] a range that passed valid_range?
      # @return [SemverDialects::Interval]
      # @raise [SemverDialects::Error] when the dialect cannot parse the range
      def self.parse_range(dialect, range)
        SemverDialects::IntervalParser.parse(dialect, range.tr(',', ' ').gsub(/([<>]=?|=)\s*v?(?=\d)/, '\1'))
      end

      def apply(package, **)
        return unless package_version_rule?

        entry = denied.find { |e| e[:name] == package[:name] && version_matches?(e[:version], package) }
        return result(ACTION_ALLOWED) unless entry

        result(ACTION_DENIED, details: ({ reason: entry[:reason] } if entry[:reason].present?))
      end

      private

      # @param entry_version [String]
      # @param package [Hash] with :purl_type and :version
      # @return [Boolean]
      # @note Fails closed: a malformed range, or a version that cannot be compared with it, counts as a match.
      def version_matches?(entry_version, package)
        return entry_version == package[:version] unless self.class.range?(entry_version)
        return false if package[:version].blank?
        return true unless self.class.valid_range?(entry_version) && self.class.valid_exact_version?(package[:version])

        in_range?(entry_version, package)
      rescue SemverDialects::Error
        true
      end

      # @param range [String]
      # @param package [Hash] with :purl_type and :version
      # @return [Boolean]
      # @raise [SemverDialects::Error] when the range or the version cannot be parsed for the package type
      def in_range?(range, package)
        dialect = ::Enums::Sbom.semver_dialects_purl_type(package[:purl_type])
        interval_set = SemverDialects::IntervalSet.new
        interval_set.add(self.class.parse_range(dialect, range))

        version = SemverDialects.parse_version(dialect, package[:version])
        interval_set.overlaps_with?(SemverDialects::Interval.from_version(version))
      end
    end
  end
end
