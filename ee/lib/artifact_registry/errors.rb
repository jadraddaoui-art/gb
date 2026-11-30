# frozen_string_literal: true

module ArtifactRegistry
  module Errors
    class Error < StandardError
      attr_reader :status, :request_id

      def initialize(message = nil, status: nil, request_id: nil)
        super(message)
        @status = status
        @request_id = request_id
      end
    end

    AuthorizationError = Class.new(Error)
    UnavailableError = Class.new(Error)
    ConfigurationError = Class.new(Error)

    class ApiError < Error
      attr_reader :code, :details

      def initialize(message = nil, status: nil, code: nil, request_id: nil, details: nil)
        super(message, status: status, request_id: request_id)
        @code = code
        @details = details
      end
    end

    # A 403 that names a namespace state the platform set, not a credential failure, so it is never reported.
    class NamespaceStateError < ApiError
      CODES = %w[namespace_suspended namespace_limit_blocked namespace_disabled namespace_blocked].freeze
    end
  end
end
