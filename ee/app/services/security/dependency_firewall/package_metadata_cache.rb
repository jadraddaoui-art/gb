# frozen_string_literal: true

module Security
  module DependencyFirewall
    class PackageMetadataCache
      TTL = 5.minutes

      Entry = Struct.new(:license_names, :vulnerabilities, :malicious_packages, keyword_init: true)

      # @param purl_type [String]
      # @param name [String]
      # @param version [String, nil]
      def initialize(purl_type:, name:, version:)
        @purl_type = purl_type
        digest = Digest::SHA256.hexdigest([name, version.to_s].join("\0"))[0, 32]
        @key = "dependency_firewall:package_metadata:v1:#{purl_type}:#{digest}"
      end

      # @return [Entry, nil] nil on a miss, an unreadable entry, or a Redis error
      def read
        value = with_redis { |redis| redis.get(@key) }

        decode(value) if value
      rescue TypeError, JSON::ParserError => e
        ::Gitlab::ErrorTracking.track_exception(e, purl_type: @purl_type)
        nil
      end

      # @param metadata [Entry]
      # @return [void]
      def write(metadata)
        with_redis { |redis| redis.set(@key, encode(metadata), ex: TTL.to_i) }

        nil
      end

      private

      # @yieldparam redis [Redis]
      # @return [Object, nil] the block's value, or nil when Redis is unavailable
      def with_redis
        ::Gitlab::Redis::Cache.with { |redis| yield redis }
      rescue ::Redis::BaseError, ::RedisClient::Error, ::ConnectionPool::TimeoutError => e
        ::Gitlab::ErrorTracking.track_exception(e, purl_type: @purl_type)
        nil
      end

      # @param metadata [Entry]
      # @return [String]
      def encode(metadata)
        ::Gitlab::Json.dump([
          metadata.license_names,
          metadata.vulnerabilities.map { |vulnerability| vulnerability.values_at(:id, :severity) },
          metadata.malicious_packages.flat_map { |package| package.values_at(:advisory_xid) }
        ])
      end

      # @param value [String]
      # @return [Entry]
      # @raise [JSON::ParserError, TypeError] when the value is not JSON holding three arrays
      def decode(value)
        license_names, vulnerabilities, malicious_packages = ::Gitlab::Json::SafeParser.parse(value)
        raise TypeError, 'unexpected package metadata shape' unless
          [license_names, vulnerabilities, malicious_packages].all?(Array)

        Entry.new(
          license_names: license_names,
          vulnerabilities: vulnerabilities.map { |id, severity| { id: id, severity: severity } },
          malicious_packages: malicious_packages.map { |advisory_xid| { advisory_xid: advisory_xid } }
        )
      end
    end
  end
end
