# frozen_string_literal: true

module Mutations
  module Security
    module Finding
      class RevertToDetected < BaseMutation
        graphql_name 'SecurityFindingRevertToDetected'

        authorize :revert_vulnerability

        field :security_finding,
          ::Types::PipelineSecurityReportFindingType,
          null: true,
          description: 'Finding reverted to detected.'

        argument :uuid,
          GraphQL::Types::String,
          required: true,
          description: 'UUID of the finding to be dismissed.'

        argument :comment,
          GraphQL::Types::String,
          required: false,
          validates: { length: { maximum: ::Vulnerabilities::StateTransition::COMMENT_MAX_LENGTH } },
          description: 'Comment that explains why the finding was reverted to detected ' \
            'status (maximum 50,000 characters).'

        def resolve(uuid:, comment: nil)
          security_finding = authorized_find!(uuid: uuid)
          project = security_finding.project
          vulnerability = security_finding.vulnerability
          dismissal_feedback = security_finding.dismissal_feedback

          result =
            if vulnerability
              ::Vulnerabilities::RevertToDetectedService.new(current_user, vulnerability, comment).execute
            elsif dismissal_feedback # eslif to be removed with https://gitlab.com/gitlab-org/gitlab/-/issues/324899
              revert_dismissal_feedback(project, dismissal_feedback)
            end

          {
            security_finding: security_finding.reset,
            errors: result&.errors || []
          }
        end

        private

        # @note Without a vulnerability, removing the feedback needs admin_vulnerability (see FeedbackPolicy).
        def revert_dismissal_feedback(project, dismissal_feedback)
          VulnerabilityFeedback::DestroyService
            .new(project, current_user, dismissal_feedback, revert_vulnerability_state: false)
            .execute
        rescue Gitlab::Access::AccessDeniedError
          raise_resource_not_available_error!
        end

        def find_object(uuid:)
          # The with_feedbacks and with_pipeline_entities can be removed with
          # https://gitlab.com/gitlab-org/gitlab/-/issues/324899
          ::Security::Finding
            .with_vulnerability
            .with_feedbacks
            .with_pipeline_entities
            .find_by_uuid(uuid)
        end
      end
    end
  end
end
