# frozen_string_literal: true

class Vulnerabilities::ResponseEntity < Grape::Entity
  expose :headers, documentation: { type: 'Hash', is_array: true }
  expose :reason_phrase
  expose :status_code
  expose :body
end
