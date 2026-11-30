# frozen_string_literal: true

module Analytics
  module AggregationEngines
    class DoraMetrics < Gitlab::Database::Aggregation::ClickHouse::Engine
      self.table_name = 'siphon_dora_daily_metrics'

      include Support::BaseAggregationScope

      metrics do
        count description: 'Total number of daily DORA metric rows'
      end
    end
  end
end
