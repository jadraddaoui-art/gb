# frozen_string_literal: true

# The migration lock pauses ClickHouse workers, so no event reaches both the backfill and the view.
class RebuildAiCodeSuggestionsWithTraversalPath < ClickHouse::Migration
  TABLE = 'ai_code_suggestions'
  NEW_TABLE = 'ai_code_suggestions_new'
  VIEW = 'ai_code_suggestions_mv'
  # Sentinel rows that still carry a namespace are stale copies of rows bound to an organization.
  SOURCE_FILTER = "NOT (traversal_path = '0/' AND toUInt64OrZero(splitByChar('/', namespace_path)[1]) != 0)"

  def up
    rebuild(with_traversal_path: true) unless traversal_path_in_sorting_key?
    create_view(with_traversal_path: true)
    execute("DROP TABLE IF EXISTS #{NEW_TABLE}")
  end

  def down
    rebuild(with_traversal_path: false) if traversal_path_in_sorting_key?
    create_view(with_traversal_path: false)
    execute("DROP TABLE IF EXISTS #{NEW_TABLE}")
  end

  private

  def rebuild(with_traversal_path:)
    execute("DROP TABLE IF EXISTS #{NEW_TABLE}")
    execute(create_table_sql(with_traversal_path))

    source_partition_ids.each do |partition_id|
      execute(<<~SQL)
        INSERT INTO #{NEW_TABLE} (#{column_names(with_traversal_path)})
        #{select_sql(with_traversal_path, "e._partition_id = '#{partition_id}' AND #{SOURCE_FILTER}")}
      SQL
    end

    safe_table_swap(TABLE, NEW_TABLE)
  end

  def create_view(with_traversal_path:)
    execute("DROP VIEW IF EXISTS #{VIEW}")
    execute(<<~SQL)
      CREATE MATERIALIZED VIEW IF NOT EXISTS #{VIEW} TO #{TABLE} AS
      #{select_sql(with_traversal_path)}
    SQL
  end

  def select_sql(with_traversal_path, filter = nil)
    traversal_path = 'e.traversal_path AS traversal_path,' if with_traversal_path
    traversal_path_group = 'e.traversal_path,' if with_traversal_path

    <<~SQL
      SELECT
        JSONExtractString(e.extras, 'unique_tracking_id') AS uid,
        #{traversal_path}
        e.namespace_path AS namespace_path,
        e.user_id AS user_id,
        min(e.timestamp) AS timestamp,
        minIfState(toNullable(e.timestamp), e.event = 2) AS shown_at,
        maxIfState(toNullable(e.timestamp), e.event = 3) AS accepted_at,
        maxIfState(toNullable(e.timestamp), e.event = 4) AS rejected_at,
        any(JSONExtractString(e.extras, 'language')) AS language,
        any(JSONExtractString(e.extras, 'branch_name')) AS branch_name,
        any(JSONExtractString(e.extras, 'ide_name')) AS ide_name,
        any(JSONExtractString(e.extras, 'ide_vendor')) AS ide_vendor,
        any(JSONExtractString(e.extras, 'ide_version')) AS ide_version,
        any(JSONExtractString(e.extras, 'extension_name')) AS extension_name,
        any(JSONExtractString(e.extras, 'extension_version')) AS extension_version,
        any(JSONExtractString(e.extras, 'language_server_version')) AS language_server_version,
        any(JSONExtractString(e.extras, 'model_name')) AS model_name,
        any(JSONExtractString(e.extras, 'model_engine')) AS model_engine,
        max(JSONExtractUInt(e.extras, 'suggestion_size')) AS suggestion_size
      FROM ai_usage_events AS e
      WHERE e.event IN (2, 3, 4) #{"AND #{filter}" if filter}
      GROUP BY uid, #{traversal_path_group} e.namespace_path, e.user_id
    SQL
  end

  def column_names(with_traversal_path)
    [
      'uid', ('traversal_path' if with_traversal_path), 'namespace_path', 'user_id', 'timestamp',
      'shown_at', 'accepted_at', 'rejected_at', 'language', 'branch_name', 'ide_name', 'ide_vendor',
      'ide_version', 'extension_name', 'extension_version', 'language_server_version', 'model_name',
      'model_engine', 'suggestion_size'
    ].compact.join(', ')
  end

  def create_table_sql(with_traversal_path)
    traversal_path_column = "traversal_path String DEFAULT '0/' CODEC(ZSTD(3)),"
    order_by =
      if with_traversal_path
        'traversal_path, user_id, uid, language, branch_name, ide_name, ide_vendor, ide_version, ' \
          'extension_name, extension_version, language_server_version, model_name, model_engine'
      else
        'namespace_path, user_id, uid'
      end

    <<~SQL
      CREATE TABLE IF NOT EXISTS #{NEW_TABLE}
      (
        uid String,
        #{traversal_path_column if with_traversal_path}
        namespace_path String,
        user_id UInt64,
        timestamp DateTime64(6, 'UTC'),
        shown_at AggregateFunction(minIf, Nullable(DateTime64(6, 'UTC')), UInt8),
        accepted_at AggregateFunction(maxIf, Nullable(DateTime64(6, 'UTC')), UInt8),
        rejected_at AggregateFunction(maxIf, Nullable(DateTime64(6, 'UTC')), UInt8),
        language String,
        branch_name String,
        ide_name String,
        ide_vendor String,
        ide_version String,
        extension_name String,
        extension_version String,
        language_server_version String,
        model_name String,
        model_engine String,
        suggestion_size SimpleAggregateFunction(max, UInt64),
        INDEX idx_ai_code_suggestions_timestamp timestamp TYPE minmax GRANULARITY 1
      )
      ENGINE = AggregatingMergeTree
      PARTITION BY toYYYYMM(timestamp)
      ORDER BY (#{order_by})
    SQL
  end

  def source_partition_ids
    connection
      .select('SELECT DISTINCT _partition_id AS partition_id FROM ai_usage_events ORDER BY partition_id')
      .pluck('partition_id')
  end

  def traversal_path_in_sorting_key?
    query = ClickHouse::Client::Query.new(
      raw_query: <<~SQL,
        SELECT startsWith(sorting_key, 'traversal_path') AS leads
        FROM system.tables
        WHERE database = {database:String} AND name = {table:String}
      SQL
      placeholders: { database: connection.database_name, table: TABLE }
    )

    connection.select(query).first&.fetch('leads').to_i == 1
  end
end
