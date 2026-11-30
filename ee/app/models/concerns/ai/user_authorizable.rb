# frozen_string_literal: true

module Ai
  module UserAuthorizable
    extend ActiveSupport::Concern

    AMAZON_Q_FEATURES = [
      :code_suggestions,
      :chat,
      :duo_chat, # alternate name of (classic, non-agentic) :chat
      :explain_vulnerability,
      :generate_commit_message,
      :glab_ask_git_command,
      :resolve_vulnerability,
      :review_merge_request,
      :summarize_comments,
      :troubleshoot_job,
      :generate_description,
      :summarize_review,
      :summarize_new_merge_request
    ].freeze

    DAP_ENFORCED_UNIT_PRIMITIVES = %w[duo_agent_platform duo_chat].freeze
    CODE_SUGGESTIONS_UNIT_PRIMITIVES = %w[code_suggestions complete_code generate_code].freeze

    UNPAID_ENABLEMENT_TYPES = %w[duo_core tier].freeze

    THROUGH_NAMESPACE_ACCESS_FEATURE_MAP = {
      explain_vulnerability: :duo_classic,
      resolve_vulnerability: :duo_classic,
      summarize_review: :duo_classic,
      generate_description: :duo_classic,
      generate_commit_message: :duo_classic,
      chat: :duo_classic,
      duo_chat: :duo_classic,
      summarize_new_merge_request: :duo_classic,
      categorize_question: :duo_classic,
      review_merge_request: :duo_classic,
      glab_ask_git_command: :duo_classic,
      code_suggestions: :duo_classic,
      troubleshoot_job: :duo_classic,
      ask_build: :duo_classic,
      ask_issue: :duo_classic,
      ask_epic: :duo_classic,
      ask_merge_request: :duo_classic,
      ask_commit: :duo_classic,
      summarize_comments: :duo_classic,
      duo_workflow: :duo_agent_platform,
      duo_agent_platform: :duo_agent_platform,
      agentic_chat: :duo_agent_platform,
      ai_catalog: :duo_agent_platform,
      ai_catalog_flows: :duo_agent_platform
    }.freeze

    Response = Struct.new(
      :allowed?,
      :namespace_ids,
      :namespace_ids_from_all_addons,
      :enablement_type,
      :authorized_by_duo_core,
      keyword_init: true
    ) do
      def initialize(**kwargs)
        kwargs[:namespace_ids_from_all_addons] ||= kwargs[:namespace_ids]
        super
      end

      def unpaid?
        UNPAID_ENABLEMENT_TYPES.include?(enablement_type)
      end

      # A cached response is shared by every caller in the request, so freeze the arrays too.
      def freeze
        namespace_ids.freeze
        namespace_ids_from_all_addons.freeze
        super
      end
    end

    included do
      def allowed_to_use?(
        ai_feature,
        unit_primitive_name: nil,
        licensed_feature: :ai_features,
        root_namespace: nil
      )
        allowed_to_use(
          ai_feature,
          unit_primitive_name: unit_primitive_name,
          licensed_feature: licensed_feature,
          root_namespace: root_namespace
        ).allowed?
      end

      def allowed_to_use_for_resource?(*args, resource:, **kwargs)
        auth_response = allowed_to_use(*args, **kwargs)

        return false unless auth_response.allowed?
        return true unless saas? # We only check for namespaces in SaaS

        (resource.respond_to?(:root_ancestor) &&
          auth_response.namespace_ids_from_all_addons.include?(resource.root_ancestor.id)) ||
          user_preference.duo_default_namespace_with_fallback.present?
      end

      def allowed_by_namespace_ids(...)
        allowed_to_use(...).namespace_ids
      end

      def allowed_to_use(ai_feature, root_namespace: nil, **options)
        # Without a root namespace, `Ai::UserAuthorizer#governing_namespace` falls back to the
        # project or group from the application context, and that context can change during a request.
        cache_key = [
          :duo_allowed_to_use, id, ai_feature, root_namespace&.id, options,
          Gitlab::ApplicationContext.current_context_attribute(:project),
          Gitlab::ApplicationContext.current_context_attribute(:root_namespace)
        ]

        Gitlab::SafeRequestStore.fetch(cache_key) do
          auth_user = authorization_user
          next auth_user.allowed_to_use(ai_feature, root_namespace: root_namespace, **options) if auth_user != self

          response = duo_entitlement(ai_feature, root_namespace: root_namespace, **options)

          apply_identity_verification_gate(response, ai_feature, root_namespace).freeze
        end
      end

      def duo_entitlement(
        ai_feature,
        unit_primitive_name: nil,
        licensed_feature: :ai_features,
        feature_setting: nil,
        root_namespace: nil
      )
        auth_user = authorization_user
        if auth_user != self
          # Service accounts cannot hold add-on subscriptions; all checks below must run against the linked human user.
          return auth_user.duo_entitlement(
            ai_feature,
            unit_primitive_name: unit_primitive_name,
            licensed_feature: licensed_feature,
            feature_setting: feature_setting,
            root_namespace: root_namespace
          )
        end

        amazon_q_response = check_amazon_q_feature(ai_feature)
        return amazon_q_response if amazon_q_response

        through_namespace_response =
          ::Ai::UserAuthorizer.for(self).check_access_through_namespace(ai_feature, root_namespace)
        return through_namespace_response if through_namespace_response&.allowed? == false

        # Check if feature and unit primitive are valid and available
        feature_data = Gitlab::Llm::Utils::AiFeaturesCatalogue.search_by_name(ai_feature)
        return denied_response unless feature_data

        # NOTE: Callers must pass unit_primitive_name explicitly for features where the ai_feature
        # name differs from the unit primitive name (e.g. agentic chat requires unit_primitive_name: :duo_chat).
        # Without it, feature_for_unit_primitive won't resolve the correct feature setting.
        feature_setting ||= get_self_hosted_feature_setting(unit_primitive_name || ai_feature)

        # Access through DAP Self-hosted
        self_hosted_dap_response = check_dap_self_hosted_feature(feature_setting)
        return self_hosted_dap_response if self_hosted_dap_response

        unit_primitive = get_unit_primitive_model(
          unit_primitive_name || ai_feature,
          feature_setting: feature_setting
        )
        return denied_response unless unit_primitive

        authorize_unit_primitive(unit_primitive, ai_feature, feature_data, licensed_feature)
      end

      private

      def check_dap_self_hosted_feature(feature_setting)
        return unless feature_setting&.self_hosted?

        dap_features = %w[
          duo_agent_platform
          duo_agent_platform_agentic_chat
          duo_developer
          recommend_reviewers_assign
          risk_classification
          vulnerability_context_flow
          risk_assessment
        ]

        # Code Suggestion feature are considered DAP feature for online cloud licenses
        # See https://gitlab.com/gitlab-org/gitlab/-/issues/593893#note_3214359210 for more details
        dap_features.concat(%w[code_generations code_completions]) if ::License.current&.online_cloud_license?

        return unless dap_features.include?(feature_setting.feature)

        enablement_type = 'self_hosted_usage_billing'

        if ::License.current&.offline_cloud_license?
          purchases = GitlabSubscriptions::AddOnPurchase.for_self_managed.for_self_hosted_dap.active
          enablement_type = 'self_hosted_dap'
          return denied_response unless purchases.exists?
        end

        Response.new(
          allowed?: true,
          namespace_ids: [],
          enablement_type: enablement_type,
          authorized_by_duo_core: false
        )
      end

      def get_unit_primitive_model(unit_primitive_name, feature_setting: nil)
        return Gitlab::CloudConnector::DataModel::UnitPrimitive.find_by_name(unit_primitive_name) if
          ::Gitlab::Saas.feature_available?(:cloud_connector_static_catalog)

        feature_setting ||= ::Ai::FeatureSetting.feature_for_unit_primitive(unit_primitive_name)

        unit_primitive_name = :self_hosted_models if feature_setting&.self_hosted?

        Gitlab::CloudConnector::DataModel::UnitPrimitive.find_by_name(unit_primitive_name)
      end

      def get_self_hosted_feature_setting(unit_primitive_name)
        # do not run this logic on gitlab.com as self-hosted models are available only
        # for self-managed instances
        return if ::Gitlab::Saas.feature_available?(:cloud_connector_static_catalog)

        ::Ai::FeatureSetting.feature_for_unit_primitive(unit_primitive_name)
      end

      def check_add_on_purchases(unit_primitive)
        add_ons = unit_primitive[:add_ons] || []

        # The seat lookup below depends only on the add-ons, not on the root namespace or
        # the unit primitive. One request checks it for several of both, so share the result.
        Gitlab::SafeRequestStore.fetch(['users', id, 'add_on_purchases_response', add_ons]) do
          add_on_purchases_response(unit_primitive, add_ons)&.freeze
        end
      end

      def add_on_purchases_response(unit_primitive, add_ons)
        # NOTE: We are passing `nil` as the resource to avoid filtering by namespace.
        # This is _not_ a good use of this API, and we should separate filtering by namespace
        # from filtering by user seat assignments. While this works, it will actually join
        # all add-on purchases in all tenant namespaces, which is not ideal.
        purchases = GitlabSubscriptions::AddOnPurchase.for_active_add_ons(add_ons, nil)

        self_hosted_dap_add_on = purchases.for_self_hosted_dap

        # For self-hosted DAP, all users get access without explicit assignment
        # For other add-ons, check if the user is explicitly assigned
        purchases = purchases.assigned_to_user(self) unless self_hosted_dap_add_on.any?

        return unless purchases.any?

        namespace_ids = purchases.uniq_namespace_ids

        namespace_ids_from_all_addons = namespace_ids
        duo_core_response = check_duo_core_features(unit_primitive)
        if duo_core_response&.allowed?
          namespace_ids_from_all_addons += duo_core_response.namespace_ids
          namespace_ids_from_all_addons.uniq!
        end

        Response.new(
          allowed?: true,
          namespace_ids: namespace_ids,
          namespace_ids_from_all_addons: namespace_ids_from_all_addons,
          enablement_type: purchases.last.normalized_add_on_name,
          authorized_by_duo_core: false
        )
      end

      def check_duo_core_features(unit_primitive)
        return unless active? && !bot?

        add_ons = unit_primitive[:add_ons] || []

        return unless add_ons.include?("duo_core") && duo_core_add_on?

        if saas?
          groups = ::Ai::UserAuthorizer.for(self).groups_with_duo_core_enabled
          return unless groups.any?

          Response.new(
            allowed?: true,
            namespace_ids: groups.ids,
            enablement_type: duo_core_add_on_purchase.normalized_add_on_name,
            authorized_by_duo_core: true
          )
        elsif ::Ai::Setting.duo_core_features_enabled?(organization)
          Response.new(
            allowed?: true,
            namespace_ids: [],
            enablement_type: duo_core_add_on_purchase.normalized_add_on_name,
            authorized_by_duo_core: true
          )
        end
      end

      def dap_enforced_for_credits?(unit_primitive, purchases)
        name = unit_primitive[:name].to_s
        return true if name.in?(DAP_ENFORCED_UNIT_PRIMITIVES)
        return false unless name.in?(CODE_SUGGESTIONS_UNIT_PRIMITIVES)

        purchases.any? do |purchase|
          Feature.enabled?(
            :code_suggestions_credits_require_duo_agent_platform, purchase.namespace || :instance,
            type: :gitlab_com_derisk
          )
        end
      end

      def check_gitlab_credits_access(unit_primitive, ai_feature)
        return unless active? && !bot?

        return unless unit_primitive[:add_ons]&.include?("gitlab_credits")

        purchases = ::Ai::UserAuthorizer.for(self).gitlab_credits_purchases
        return unless purchases.any?

        if dap_enforced_for_credits?(unit_primitive, purchases)
          return denied_response if ai_feature == :chat

          return unless ::Ai::UserAuthorizer.for(self).duo_agent_platform_enabled_via_credits?
        end

        Response.new(
          allowed?: true,
          namespace_ids: purchases.filter_map(&:namespace_id).uniq,
          enablement_type: purchases.last.normalized_add_on_name,
          authorized_by_duo_core: false
        )
      end

      def check_free_access(unit_primitive, feature_data, licensed_feature)
        return unless unit_primitive.free_access?

        if saas?
          check_saas_free_access(feature_data)
        else
          check_sm_free_access(licensed_feature)
        end
      end

      def check_saas_free_access(feature_data)
        seats = namespaces_allowed_in_com(feature_data[:maturity])

        if seats.any?
          Response.new(allowed?: true, namespace_ids: seats, enablement_type: 'tier', authorized_by_duo_core: false)
        else
          denied_response
        end
      end

      def check_sm_free_access(licensed_feature)
        Response.new(allowed?: licensed_to_use_in_sm?(licensed_feature), namespace_ids: [],
          authorized_by_duo_core: false)
      end

      def denied_response
        Response.new(allowed?: false, namespace_ids: [], authorized_by_duo_core: false)
      end

      def authorize_unit_primitive(unit_primitive, ai_feature, feature_data, licensed_feature)
        check_add_on_purchases(unit_primitive) ||
          check_duo_core_features(unit_primitive) ||
          check_gitlab_credits_access(unit_primitive, ai_feature) ||
          check_free_access(unit_primitive, feature_data, licensed_feature) ||
          denied_response
      end

      def apply_identity_verification_gate(response, ai_feature, root_namespace)
        return response unless identity_verification_required?(ai_feature, root_namespace, entitlement: response)

        denied_response
      end

      def identity_verification_required?(ai_feature, root_namespace, entitlement: nil)
        ::Users::IdentityVerification::AuthorizeDuo.new(
          user: self, ai_feature: ai_feature, root_namespace: root_namespace, entitlement: entitlement
        ).identity_verification_required?
      end

      def duo_core_add_on?
        duo_core_add_on_purchase.present?
      end

      def duo_core_add_on_purchase
        @duo_core_add_on_purchase ||= GitlabSubscriptions::AddOnPurchase.for_duo_core.for_user(self).active.first
      end

      def check_amazon_q_feature(ai_feature)
        return unless ::Ai::AmazonQ.connected?
        return unless AMAZON_Q_FEATURES.include?(ai_feature)

        Response.new(
          allowed?: true,
          namespace_ids: [],
          enablement_type: 'duo_amazon_q',
          authorized_by_duo_core: false
        )
      end

      def namespaces_allowed_in_com(maturity)
        namespaces = member_namespaces.with_ai_supported_plan
        namespaces = namespaces.namespace_settings_with_ai_features_enabled if maturity != :ga
        namespaces.ids
      end

      def licensed_to_use_in_sm?(licensed_feature)
        License.feature_available?(licensed_feature)
      end

      def saas?
        Gitlab::Saas.feature_available?(:gitlab_com_subscriptions)
      end
    end
  end
end
