# frozen_string_literal: true

# The migration lock pauses ClickHouse workers, so no event reaches both the backfill and the view.
class RebuildAgentPlatformSessionsWithTraversalPath < ClickHouse::Migration
  TABLE = 'agent_platform_sessions'
  NEW_TABLE = 'agent_platform_sessions_new'
  VIEW = 'agent_platform_sessions_mv'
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
        #{select_sql(with_traversal_path, "_partition_id = '#{partition_id}' AND #{SOURCE_FILTER}")}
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
    paths = with_traversal_path ? 'traversal_path, namespace_path' : 'namespace_path'

    <<~SQL
      SELECT
        user_id,
        #{paths},
        JSONExtractUInt(extras, 'project_id') AS project_id,
        JSONExtractUInt(extras, 'session_id') AS session_id,
        JSONExtractString(extras, 'flow_type') AS flow_type,
        JSONExtractString(extras, 'environment') AS environment,
        toYear(timestamp) AS session_year,
        anyIfState(toNullable(timestamp), event = 8) AS created_event_at,
        anyIfState(toNullable(timestamp), event = 9) AS started_event_at,
        anyIfState(toNullable(timestamp), event = 19) AS finished_event_at,
        anyIfState(toNullable(timestamp), event = 20) AS dropped_event_at,
        anyIfState(toNullable(timestamp), event = 21) AS stopped_event_at,
        anyIfState(toNullable(timestamp), event = 22) AS resumed_event_at
      FROM ai_usage_events
      WHERE event IN (8, 9, 19, 20, 21, 22) AND JSONExtractString(extras, 'session_id') != ''
        #{"AND #{filter}" if filter}
      GROUP BY #{paths}, user_id, session_id, flow_type, project_id, environment, toYear(timestamp)
    SQL
  end

  def column_names(with_traversal_path)
    [
      'user_id', ('traversal_path' if with_traversal_path), 'namespace_path', 'project_id', 'session_id',
      'flow_type', 'environment', 'session_year', 'created_event_at', 'started_event_at', 'finished_event_at',
      'dropped_event_at', 'stopped_event_at', 'resumed_event_at'
    ].compact.join(', ')
  end

  def create_table_sql(with_traversal_path)
    traversal_path_column = "traversal_path String DEFAULT '0/' CODEC(ZSTD(3)),"
    order_by =
      if with_traversal_path
        'traversal_path, user_id, session_id, flow_type, project_id, environment'
      else
        'namespace_path, user_id, session_id, flow_type'
      end

    <<~SQL
      CREATE TABLE IF NOT EXISTS #{NEW_TABLE}
      (
        user_id UInt64,
        #{traversal_path_column if with_traversal_path}
        namespace_path String,
        project_id UInt64,
        session_id UInt64,
        flow_type String,
        environment String,
        session_year UInt16,
        created_event_at AggregateFunction(anyIf, Nullable(DateTime64(6, 'UTC')), UInt8),
        started_event_at AggregateFunction(anyIf, Nullable(DateTime64(6, 'UTC')), UInt8),
        finished_event_at AggregateFunction(anyIf, Nullable(DateTime64(6, 'UTC')), UInt8),
        dropped_event_at AggregateFunction(anyIf, Nullable(DateTime64(6, 'UTC')), UInt8),
        stopped_event_at AggregateFunction(anyIf, Nullable(DateTime64(6, 'UTC')), UInt8),
        resumed_event_at AggregateFunction(anyIf, Nullable(DateTime64(6, 'UTC')), UInt8)
      )
      ENGINE = AggregatingMergeTree
      PARTITION BY session_year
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
