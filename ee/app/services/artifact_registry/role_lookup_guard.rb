# frozen_string_literal: true

module ArtifactRegistry
  # Caller checks and error wording shared by the services that read role assignments.
  module RoleLookupGuard
    private

    def role_lookup_error
      unless current_user
        return error(s_('ArtifactRegistry|You must be signed in to read role assignments.'), reason: :signed_out)
      end

      return error(s_('ArtifactRegistry|Organization could not be determined.')) unless organization

      if composite_identity_caller?
        return error(s_('ArtifactRegistry|Composite identity callers cannot read role assignments.'),
          reason: :permission_denied)
      end

      error(not_found_message, reason: :not_found) unless caller_in_organization?
    end

    def fallback_error_message(reason)
      case reason
      when :not_found
        not_found_message
      when :permission_denied
        s_('ArtifactRegistry|You are not authorized to read these role assignments.')
      when :invalid_request
        s_('ArtifactRegistry|The role assignment lookup request was invalid.')
      else
        s_('ArtifactRegistry|The role assignment lookup could not be completed.')
      end
    end

    def not_found_message
      s_('ArtifactRegistry|The requested resources could not be found.')
    end
  end
end
