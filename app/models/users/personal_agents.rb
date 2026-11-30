# frozen_string_literal: true

module Users
  # A personal agent is a service account owned by one user, recorded in its provisioned_by_user_id.
  module PersonalAgents
    # @param user [User, nil]
    # @return [Boolean]
    def self.agent?(user)
      return false unless user

      user.service_account? && user.provisioned_by_user_id.present?
    end
  end
end
