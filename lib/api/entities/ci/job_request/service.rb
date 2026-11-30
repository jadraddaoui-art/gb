# frozen_string_literal: true

module API
  module Entities
    module Ci
      module JobRequest
        class Service < Grape::Entity
          expose :name, :entrypoint
          expose :ports, using: Entities::Ci::JobRequest::Port, documentation: { is_array: true }

          expose :executor_opts
          expose :pull_policy
          expose :alias, :command
          expose :variables, documentation: { type: 'Hash', is_array: true, nullable: true }
        end
      end
    end
  end
end
