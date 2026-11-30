# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Analytics::AggregationEngines::DoraMetrics, :click_house, time_travel_to: '2026-01-30',
  type: :aggregation_engine,
  feature_category: :dora_metrics do
  let(:engine) { described_class.new(context: engine_context) }
  let(:engine_context) { { scope: ClickHouse::Client::QueryBuilder.new(described_class.table_name) } }

  let_it_be(:group) { create(:group) }
  let_it_be(:subgroup) { create(:group, parent: group) }
  let_it_be(:project_in_group) { create(:project, group: group) }
  let_it_be(:project_in_subgroup) { create(:project, group: subgroup) }
  let_it_be(:other_project) { create(:project) }

  let(:total_count_request) { { metrics: [{ identifier: :total_count }] } }
  let(:daily_metrics_data) { [{ id: 1 }] }

  before do
    clickhouse_fixture(:siphon_dora_daily_metrics, daily_metrics_data.map do |row|
      project = row[:project] || project_in_group

      row.reverse_merge(
        project_id: project.id,
        environment_id: 1,
        date: 10.days.ago.to_date,
        deployment_frequency: 1,
        traversal_path: project.project_namespace.traversal_path(with_organization: true).to_s,
        _siphon_replicated_at: 10.days.ago,
        _siphon_deleted: false
      ).except(:project)
    end)
  end

  describe '.prepare_base_aggregation_scope' do
    let(:daily_metrics_data) do
      [
        { id: 1, project: project_in_group },
        { id: 2, project: project_in_subgroup },
        { id: 3, project: other_project }
      ]
    end

    subject(:result) do
      scope = described_class.prepare_base_aggregation_scope(send(scope_key))
      ClickHouse::Client.select(scope, :main)
    end

    where(:scope_key, :expected_ids) do
      [
        [:project_in_group, [1]],
        [:group,            [1, 2]],
        [:subgroup,         [2]],
        [:other_project,    [3]]
      ]
    end

    with_them do
      it 'returns records scoped to the provided context object' do
        expect(result.pluck('id')).to match_array(expected_ids)
      end
    end

    context 'with multiple scope objects' do
      it 'combines the scopes with OR' do
        scope = described_class.prepare_base_aggregation_scope([subgroup, other_project])

        expect(ClickHouse::Client.select(scope, :main).pluck('id')).to match_array([2, 3])
      end
    end

    context 'with no scope objects' do
      it 'raises an ArgumentError' do
        expect { described_class.prepare_base_aggregation_scope([]) }.to raise_error(ArgumentError)
      end
    end
  end

  describe 'versioning' do
    it 'deduplicates by the table primary key' do
      expect(described_class.table_primary_key).to eq(%w[traversal_path date environment_id id])
      expect(described_class.versioning_config)
        .to eq(column: '_siphon_replicated_at', deleted_marker: '_siphon_deleted')
    end

    context 'when a row was updated' do
      let(:daily_metrics_data) do
        [
          { id: 1, deployment_frequency: 1, _siphon_replicated_at: 10.days.ago },
          { id: 1, deployment_frequency: 3, _siphon_replicated_at: 9.days.ago },
          { id: 2, environment_id: 2, _siphon_replicated_at: 10.days.ago }
        ]
      end

      it 'counts each row once' do
        expect(engine).to execute_aggregation(total_count_request).and_return([{ total_count: 2 }])
      end
    end

    context 'when the latest version of a row is deleted' do
      let(:daily_metrics_data) do
        [
          { id: 1, _siphon_replicated_at: 10.days.ago },
          { id: 1, _siphon_replicated_at: 9.days.ago, _siphon_deleted: true },
          { id: 2, environment_id: 2, _siphon_replicated_at: 10.days.ago }
        ]
      end

      it 'excludes the deleted row' do
        expect(engine).to execute_aggregation(total_count_request).and_return([{ total_count: 1 }])
      end
    end

    # Siphon reconciles traversal_path changes by marking the row under its old path as deleted.
    context 'when the project moved to another group' do
      let(:old_traversal_path) { other_project.project_namespace.traversal_path(with_organization: true).to_s }

      let(:daily_metrics_data) do
        [
          { id: 1, traversal_path: old_traversal_path, _siphon_replicated_at: 10.days.ago },
          { id: 1, traversal_path: old_traversal_path, _siphon_replicated_at: 9.days.ago, _siphon_deleted: true },
          { id: 1, _siphon_replicated_at: 9.days.ago }
        ]
      end

      it 'counts the row once, under its new path' do
        expect(engine).to execute_aggregation(total_count_request).and_return([{ total_count: 1 }])

        scope = described_class.prepare_base_aggregation_scope(group)
        group_engine = described_class.new(context: { scope: scope })

        expect(group_engine).to execute_aggregation(total_count_request).and_return([{ total_count: 1 }])
      end
    end
  end

  describe 'metrics' do
    describe 'total_count' do
      let(:daily_metrics_data) do
        [
          { id: 1, date: 10.days.ago.to_date },
          { id: 2, date: 9.days.ago.to_date },
          { id: 3, environment_id: 2, date: 9.days.ago.to_date }
        ]
      end

      it 'counts daily metric rows' do
        expect(engine).to execute_aggregation(total_count_request).and_return([{ total_count: 3 }])
      end
    end
  end
end
