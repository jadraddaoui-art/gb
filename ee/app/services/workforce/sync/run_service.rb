# frozen_string_literal: true

module Workforce
  module Sync
    # One sync run of a tenant's people: fetch, normalize, match, write, then record the outcome. Nothing
    # is written to the people before the report is fetched and checked, so a rejected report changes
    # nothing. Logs carry identifiers and counts only, never personal data.
    class RunService
      include Gitlab::Loggable

      # Raised when the source returns no report.
      class SourceError < StandardError
        attr_reader :error_class

        def initialize(error_class)
          super('The HR source failed')
          @error_class = error_class
        end
      end
      private_constant :SourceError

      # @param hierarchy [Workforce::Hierarchy]
      # @param source [#people] returns the people rows of the tenant's HR source
      def initialize(hierarchy, source:)
        @hierarchy = hierarchy
        @source = source
        @run_id = SecureRandom.uuid
      end

      # @return [ServiceResponse]
      # @raise [ActiveRecord::ActiveRecordError] when a database statement fails, possibly after some people are
      #   written; the next run converges
      def execute
        started_at
        # Checked before the source is called, so an unsupported tenant never reaches the HR source.
        group = tenant_group

        rows = fetch_rows
        people, defects = Normalizer.call(rows)
        error = validate(people)
        return failure(error) if error

        matches, match_defects = IdentityMatching::Matcher.new(group).call(people)
        Workforce::SyncDefect.delete_for_hierarchy(hierarchy)
        counts = write_people(people, matches)
        defects += match_defects

        Workforce::SyncDefect.insert_for_hierarchy(hierarchy, defects)
        hierarchy.update!(last_sync_status: :success, last_sync_failure_reason: nil,
          last_successful_sync_at: Time.current)
        success(rows, people, matches, defects, counts)
      rescue SourceError => e
        failure(:source_failed, error_class: e.error_class)
      rescue ReportInvalid => e
        failure(:report_invalid, error_class: e.class.name)
      rescue ActiveRecord::ActiveRecordError => e
        failure(:apply_failed, error_class: e.class.name)

        raise
      end

      private

      attr_reader :hierarchy, :source, :run_id

      def started_at
        @started_at ||= Time.current
      end

      # @return [Array]
      # @raise [SourceError]
      def fetch_rows
        rows = source.people
        raise SourceError, 'NilClass' if rows.nil?

        rows.to_a
      end

      # @note A report with no valid people, such as an empty report or one whose worker ID column was renamed,
      #   would delete every stored person. It is rejected so the stored hierarchy stays until the source is fixed.
      # @param people [Array<Workforce::Sync::Normalizer::Person>]
      # @return [Symbol, nil] the failure reason
      def validate(people)
        :report_empty if people.empty?
      end

      # @note Only group tenants match users until https://gitlab.com/gitlab-org/gitlab/-/work_items/638894.
      # @return [Group]
      def tenant_group
        hierarchy.group || raise(ArgumentError, 'The workforce hierarchy sync supports group tenants only')
      end

      # @param people [Array<Workforce::Sync::Normalizer::Person>]
      # @param matches [Hash{String => Integer}]
      # @return [Hash{Symbol => Integer}]
      def write_people(people, matches)
        writer = PeopleWriter.new(hierarchy, people, matches)

        writer.upsert.merge(writer.remove)
      end

      # @return [ServiceResponse]
      def success(rows, people, matches, defects, counts)
        payload = {
          people_count: rows.size,
          invalid: rows.size - people.size,
          matched: matches.size,
          unmatched: people.size - matches.size,
          defects: defects.size,
          **counts
        }
        log(outcome: 'success', **payload)

        ServiceResponse.success(payload: payload)
      end

      # @note The last successful sync time is kept, so the integration page still shows when data last landed.
      # @param reason [Symbol] a key of Workforce::Hierarchy.last_sync_failure_reasons
      # @param error_class [String, nil]
      # @return [ServiceResponse]
      def failure(reason, error_class: nil)
        hierarchy.update!(last_sync_status: :failed, last_sync_failure_reason: reason)
        log(outcome: 'failed', failure_reason: reason.to_s, **{ Labkit::Fields::ERROR_TYPE => error_class }.compact)

        ServiceResponse.error(message: 'The workforce hierarchy sync failed', reason: reason)
      end

      # @return [void]
      def log(**fields)
        finished_at = Time.current

        Gitlab::AppJsonLogger.info(build_structured_payload_labkit(
          Labkit::Fields::LOG_MESSAGE => 'Workforce hierarchy sync finished',
          hierarchy_id: hierarchy.id,
          run_id: run_id,
          started_at: started_at.utc.iso8601(3),
          finished_at: finished_at.utc.iso8601(3),
          Labkit::Fields::DURATION_S => (finished_at - started_at).round(6),
          **fields
        ))

        nil
      end
    end
  end
end
