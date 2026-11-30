# frozen_string_literal: true

module API
  module Entities
    module Security
      module SecretDetection
        class RawTokenResult < Grape::Entity
          expose :id, documentation: { type: 'String', example: '1' }
          expose :token_type, documentation: { type: 'String', example: 'gitlab_personal_access_token' }
          expose :status, expose_nil: false,
            documentation: { type: 'String', example: 'active', values: %w[active inactive unknown],
                             desc: 'unknown means no such token was found on this instance' }
          expose :error, expose_nil: false,
            documentation: { type: 'String', example: 'unsupported_token_type', values: %w[unsupported_token_type],
                             desc: 'Present instead of status when the token could not be checked' }
        end
      end
    end
  end
end
