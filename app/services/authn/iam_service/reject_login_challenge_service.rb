# frozen_string_literal: true

module Authn
  module IamService
    class RejectLoginChallengeService
      # IAM answers one of these for an unknown, expired or already decided challenge:
      # a stale or forged request, not an outage.
      STALE_CHALLENGE_REASONS = %i[invalid_request not_found failed_precondition].freeze

      def initialize(
        challenge:,
        client: GrpcClient.new(report_invalid_requests: false, report_not_found: false,
          report_failed_precondition: false)
      )
        @challenge = challenge
        @client = client
      end

      def execute
        redirect_to = @client.reject_login_challenge(challenge: @challenge).redirect_to

        return missing_redirect_error if redirect_to.blank?
        return invalid_redirect_error unless RedirectUrlValidator.valid?(redirect_to)

        ServiceResponse.success(payload: { redirect_to: redirect_to })
      rescue GrpcClient::RequestError => e
        log_failure(reason: GrpcClient.error_label(e))
        reason = STALE_CHALLENGE_REASONS.include?(e.reason) ? :invalid_request : :service_unavailable
        ServiceResponse.error(message: e.message, reason: reason)
      end

      private

      def missing_redirect_error
        log_failure(reason: 'missing_redirect_to')
        ServiceResponse.error(
          message: 'IAM login reject response missing redirect_to',
          reason: :invalid_response
        )
      end

      def invalid_redirect_error
        log_failure(reason: 'invalid_redirect_url')
        ServiceResponse.error(
          message: 'IAM login reject response contains invalid redirect URL',
          reason: :invalid_redirect_url
        )
      end

      def log_failure(reason:)
        Gitlab::AuthLogger.error(
          message: 'IAM login challenge reject failed',
          Labkit::Fields::ERROR_TYPE => reason
        )
      end
    end
  end
end
