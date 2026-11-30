# frozen_string_literal: true

module Integrations
  class Workday < Integration
    # The integration describes one tenant, so it exists only on a top-level group.
    validates :group, presence: true, top_level_group: true

    # Matches the partial index index_integrations_on_type_new_id_when_active_and_has_group.
    scope :active_for_groups, -> { active.where.not(group_id: nil) }
    # The plan is loaded for the licensed feature check on GitLab.com.
    scope :including_group_and_plan, -> { preload(group: [:route, :gitlab_subscription]) }

    with_options if: :activated? do
      validates :people_report_url, :workforce_units_report_url, :token_url,
        presence: true,
        public_url: { schemes: %w[https], allow_blank: true }
      validates :client_id, :client_secret, :refresh_token, presence: true
    end

    field :people_report_url,
      exposes_secrets: true,
      required: true,
      title: -> { s_('WorkdayIntegration|People report URL') },
      help: -> do
        s_('WorkdayIntegration|URL of the Workday report that lists people. ' \
          'Paste the URL exactly as Workday shows it. Must use HTTPS.')
      end,
      placeholder: 'https://wd2-impl-services1.workday.com/ccx/service/customreport2/tenant/owner/people?format=json'

    field :workforce_units_report_url,
      exposes_secrets: true,
      required: true,
      title: -> { s_('WorkdayIntegration|Workforce units report URL') },
      help: -> do
        s_('WorkdayIntegration|URL of the Workday report that lists workforce units. ' \
          'Paste the URL exactly as Workday shows it. Must use HTTPS.')
      end,
      placeholder: 'https://wd2-impl-services1.workday.com/ccx/service/customreport2/tenant/owner/units?format=json'

    field :token_url,
      exposes_secrets: true,
      required: true,
      title: -> { s_('WorkdayIntegration|Token URL') },
      help: -> do
        s_('WorkdayIntegration|Token endpoint of the Workday API client. ' \
          'Paste the URL exactly as Workday shows it. Must use HTTPS.')
      end,
      placeholder: 'https://wd2-impl-services1.workday.com/ccx/oauth2/tenant/token'

    field :client_id,
      required: true,
      title: -> { s_('WorkdayIntegration|Client ID') },
      help: -> { s_('WorkdayIntegration|Client ID of the Workday API client.') }

    field :client_secret,
      type: :password,
      required: true,
      title: -> { s_('WorkdayIntegration|Client secret') },
      help: -> { s_('WorkdayIntegration|Client secret of the Workday API client.') },
      non_empty_password_title: -> { s_('WorkdayIntegration|New client secret') },
      non_empty_password_help: -> { s_('WorkdayIntegration|Leave blank to use your current client secret.') }

    field :refresh_token,
      type: :password,
      required: true,
      title: -> { s_('WorkdayIntegration|Refresh token') },
      help: -> { s_('WorkdayIntegration|Refresh token generated for the Workday API client.') },
      non_empty_password_title: -> { s_('WorkdayIntegration|New refresh token') },
      non_empty_password_help: -> { s_('WorkdayIntegration|Leave blank to use your current refresh token.') }

    def self.title
      'Workday'
    end

    def self.description
      s_('WorkdayIntegration|Import your workforce hierarchy from Workday.')
    end

    def self.help
      s_('WorkdayIntegration|Connect GitLab to the Workday reports that list your people and workforce units.')
    end

    def self.to_param
      'workday'
    end

    def self.supported_events
      []
    end

    # @param group [Group]
    # @return [Boolean]
    def self.available_for_group?(group)
      group.root? &&
        ::Feature.enabled?(:workday_integration, group) &&
        group.licensed_feature_available?(:workforce_hierarchies)
    end

    # @param group [Group]
    # @return [Integrations::Workday, nil] the saved integration, whether or not it is active or available
    def self.find_for_group(group)
      find_by(group_id: group.id)
    end

    # @note The secrets belong to the tenant and are not copied to subgroups or projects.
    def propagatable?
      false
    end

    def testable?
      false
    end

    # @note Deleted in batches, so that destroying the integration does not cascade over a
    #   whole tenant through the foreign key. Call it outside a transaction.
    def delete_workforce_hierarchy
      ::Workforce::Hierarchy.delete_for_tenant(group: group)
    end
  end
end
