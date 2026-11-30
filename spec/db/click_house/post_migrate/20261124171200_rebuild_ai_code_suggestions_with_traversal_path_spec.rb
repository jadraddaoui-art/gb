# frozen_string_literal: true

require 'spec_helper'

require Rails.root.join(
  'db/click_house/post_migrate/main/20261124171200_rebuild_ai_code_suggestions_with_traversal_path.rb'
)

RSpec.describe RebuildAiCodeSuggestionsWithTraversalPath, :click_house, feature_category: :value_stream_management do
  let(:connection) { ::ClickHouse::Connection.new(:main) }
  let(:migration) { described_class.new(connection) }

  def insert_event(uid:, event:, namespace_path:, traversal_path:)
    connection.execute(<<~SQL)
      INSERT INTO ai_usage_events (user_id, event, timestamp, namespace_path, traversal_path, extras)
      VALUES (1, #{event}, toDateTime64('2026-06-01 10:00:00', 6, 'UTC'), '#{namespace_path}', '#{traversal_path}',
        '{"unique_tracking_id":"#{uid}","suggestion_size":3}')
    SQL
  end

  def suggestions
    connection.select(<<~SQL).map { |row| row.values_at('uid', 'traversal_path', 'namespace_path', 'accepted') }
      SELECT uid, traversal_path, namespace_path, isNotNull(maxIfMerge(accepted_at)) AS accepted
      FROM ai_code_suggestions
      GROUP BY uid, traversal_path, namespace_path
      ORDER BY uid
    SQL
  end

  def sorting_key
    connection.select(<<~SQL).first['sorting_key']
      SELECT sorting_key FROM system.tables
      WHERE database = currentDatabase() AND name = 'ai_code_suggestions'
    SQL
  end

  before do
    migration.down

    insert_event(uid: 'a', event: 2, namespace_path: '9/42/', traversal_path: '1/9/42/')
    insert_event(uid: 'a', event: 3, namespace_path: '9/42/', traversal_path: '1/9/42/')
    insert_event(uid: 'b', event: 2, namespace_path: '7/8/', traversal_path: '0/')
  end

  after do
    migration.up
  end

  it 'rebuilds the table from ai_usage_events with traversal_path leading the sorting key' do
    migration.up

    expect(sorting_key).to eq(
      'traversal_path, user_id, uid, language, branch_name, ide_name, ide_vendor, ide_version, ' \
        'extension_name, extension_version, language_server_version, model_name, model_engine'
    )
    expect(suggestions).to eq([['a', '1/9/42/', '9/42/', 1]])
  end

  it 'writes traversal_path for new events' do
    migration.up
    insert_event(uid: 'c', event: 2, namespace_path: '5/6/', traversal_path: '1/5/6/')

    expect(suggestions).to include(['c', '1/5/6/', '5/6/', 0])
  end

  it 'is idempotent' do
    2.times { migration.up }

    expect(suggestions).to eq([['a', '1/9/42/', '9/42/', 1]])
  end

  it 'restores the previous layout on down' do
    expect(sorting_key).to eq('namespace_path, user_id, uid')
  end
end
