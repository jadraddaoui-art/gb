# frozen_string_literal: true

module WorkItems
  module Widgets
    class DecisionLog < Base
      delegate :project, :namespace, to: :work_item

      def self.required_user_ability
        :read_work_item_decision
      end

      # Preloaded here rather than in a resolver so every GraphQL path
      # (list and single-item) loads options in one query
      def decisions
        work_item.decisions.preload(:options)
      end
    end
  end
end
