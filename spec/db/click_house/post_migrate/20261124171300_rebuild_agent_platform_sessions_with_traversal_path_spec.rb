# frozen_string_literal: true

require 'spec_helper'

require Rails.root.join(
  'db/click_house/post_migrate/main/20261124171300_rebuild_agent_platform_sessions_with_traversal_path.rb'
)

RSpec.describe RebuildAgentPlatformSessionsWithTraversalPath, :click_house, feature_category: :value_stream_management do
  let(:connection) { ::ClickHouse::Connection.new(:main) }
  let(:migration) { described_class.new(connection) }

  def insert_event(session_id:, event:, namespace_path:, traversal_path:)
    connection.execute(<<~SQL)
      INSERT INTO ai_usage_events (user_id, event, timestamp, namespace_path, traversal_path, extras)
      VALUES (1, #{event}, toDateTime64('2026-06-01 10:00:00', 6, 'UTC'), '#{namespace_path}', '#{traversal_path}',
        '{"project_id":5,"session_id":#{session_id},"flow_type":"chat","environment":""}')
    SQL
  end

  def sessions
    connection.select(<<~SQL).map { |row| row.values_at('session_id', 'traversal_path', 'namespace_path', 'finished') }
      SELECT session_id, traversal_path, namespace_path, isNotNull(anyIfMerge(finished_event_at)) AS finished
      FROM agent_platform_sessions
      GROUP BY session_id, traversal_path, namespace_path
      ORDER BY session_id
    SQL
  end

  def sorting_key
    connection.select(<<~SQL).first['sorting_key']
      SELECT sorting_key FROM system.tables
      WHERE database = currentDatabase() AND name = 'agent_platform_sessions'
    SQL
  end

  before do
    migration.down

    insert_event(session_id: 1, event: 8, namespace_path: '9/42/', traversal_path: '1/9/42/')
    insert_event(session_id: 1, event: 19, namespace_path: '9/42/', traversal_path: '1/9/42/')
    insert_event(session_id: 2, event: 8, namespace_path: '7/8/', traversal_path: '0/')
  end

  after do
    migration.up
  end

  it 'rebuilds the table from ai_usage_events with traversal_path leading the sorting key' do
    migration.up

    expect(sorting_key).to eq('traversal_path, user_id, session_id, flow_type, project_id, environment')
    expect(sessions).to eq([[1, '1/9/42/', '9/42/', 1]])
  end

  it 'writes traversal_path for new events' do
    migration.up
    insert_event(session_id: 3, event: 8, namespace_path: '5/6/', traversal_path: '1/5/6/')

    expect(sessions).to include([3, '1/5/6/', '5/6/', 0])
  end

  it 'is idempotent' do
    2.times { migration.up }

    expect(sessions).to eq([[1, '1/9/42/', '9/42/', 1]])
  end

  it 'restores the previous layout on down' do
    expect(sorting_key).to eq('namespace_path, user_id, session_id, flow_type')
  end
end
