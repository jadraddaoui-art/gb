# frozen_string_literal: true

module Gitlab
  module Graphql
    module Subscriptions
      class CapPolicy
        attr_reader :per_scope, :per_user

        def initialize(per_scope:, per_user:, enabled_for:)
          unless [per_scope, per_user].all? { |limit| limit.is_a?(Integer) && limit > 0 }
            raise ArgumentError, 'limits must be positive integers'
          end

          @per_scope = per_scope
          @per_user = per_user
          @enabled_for = enabled_for
        end

        def enabled_for?(user)
          enabled_for.call(user)
        end

        private

        attr_reader :enabled_for
      end
    end
  end
end
