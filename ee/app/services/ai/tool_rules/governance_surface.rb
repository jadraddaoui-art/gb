# frozen_string_literal: true

module Ai
  module ToolRules
    # Single authority for resolving the governance surface (which ToolRule access
    # column applies). Prefer the server-derived entry points (`from_classification`,
    # `for_local_caller`) over `for`, the client-environment fallback.
    module GovernanceSurface
      WEB = :web
      BACKGROUND = :background

      LOCAL = :local

      # A local surface with `duo_workflow_local_tool_governance` off. Distinct from
      # `nil`, which only means "use the caller's default". Callers must check
      # `ungoverned?` and skip resolving; ResolutionService is a backstop, not the guard.
      UNGOVERNED = :ungoverned

      REFUSED = :refused

      # `web` is the legacy form of `ambient`; both reach the Duo Developer flow.
      BACKGROUND_ENVIRONMENTS = %w[web ambient].freeze

      # Rollout scope; remove at GA. Matched by reference base name so a version
      # bump doesn't silently drop governance.
      ALLOWLISTED_FLOWS = %w[developer].freeze

      # Unclassified `external` rows stay on web rules; client-executed rows read local_access
      # whatever their environment.
      LOCAL_ENVIRONMENTS = %w[ide chat chat_partial].freeze

      # `classification` wins over the client-asserted `environment`, which only feeds the
      # unclassified fallback and, for client rows, which local surface they report.
      def self.from_classification(classification, container:, workflow_definition:, environment: nil)
        unless classification
          return from_environment(environment, container: container, workflow_definition: workflow_definition)
        end

        return for_local_caller(container: container, environment: environment) if classification.client_executed?

        background_or_web(container: container, workflow_definition: workflow_definition)
      end

      # `execution_mode` is written only by the server at creation, so a client can't
      # reassert it later. Unclassified rows keep the environment fallback.
      def self.from_workflow(workflow)
        container = workflow.resource_parent

        if workflow.execution_unclassified?
          return from_environment(workflow.environment, container: container,
            workflow_definition: workflow.workflow_definition)
        end

        return for_local_caller(container: container, environment: workflow.environment) if workflow.executed_by_client?

        background_or_web(container: container, workflow_definition: workflow.workflow_definition)
      end

      # @param container [Project, Namespace, nil] its root ancestor carries the flag
      # @param environment [String, Symbol, nil] picks only the local surface reported, which
      #   auto-mode promotion reads; every local surface reads local_access
      # @return [Symbol] the local environment, LOCAL for any other, or UNGOVERNED while local
      #   governance is off
      def self.for_local_caller(container:, environment: nil)
        return UNGOVERNED unless Feature.enabled?(:duo_workflow_local_tool_governance, container&.root_ancestor)

        LOCAL_ENVIRONMENTS.include?(environment.to_s) ? environment.to_sym : LOCAL
      end

      # @param container [Project, Namespace, nil] its root ancestor carries the flag
      # @param workflow_definition [String]
      # @return [Symbol] BACKGROUND for an allowlisted flow with the flag on, otherwise WEB
      def self.background_or_web(container:, workflow_definition:)
        governed_background_flow?(container, workflow_definition) ? BACKGROUND : WEB
      end

      def self.from_environment(environment, container:, workflow_definition: nil)
        self.for(environment: environment, container: container, workflow_definition: workflow_definition) || WEB
      end

      def self.for(environment:, container:, workflow_definition: nil)
        background_surface(environment, container, workflow_definition) ||
          local_surface(environment, container)
      end

      def self.ungoverned?(surface)
        surface == UNGOVERNED
      end

      def self.refused?(surface)
        surface == REFUSED
      end

      # Shared by enforcement, the settings page and the project-rule check, so all three agree.
      #
      # @param namespace [Namespace, nil] checked on its root ancestor
      # @return [Boolean] whether un-ruled background tools default to deny
      def self.background_fail_closed?(namespace)
        root = namespace&.root_ancestor

        Feature.enabled?(:duo_workflow_background_tool_governance, root) &&
          Feature.enabled?(:duo_workflow_background_fail_closed, root)
      end

      def self.relaxed_defaults?(namespace)
        Feature.enabled?(:duo_tool_governance_relaxed_defaults, namespace&.root_ancestor)
      end

      # Shared by enforcement and the project-rule check, so both deny the same tools.
      #
      # @param tool_name [String]
      # @param mcp_tools [Ai::ToolRules::GovernedMcpTools, nil]
      # @param first_party_tools [Ai::ToolRules::FirstPartyTools, nil]
      # @return [Boolean] whether fail-closed denies the tool when the group sets no background value
      def self.fail_closed_denies?(tool_name, mcp_tools:, first_party_tools: nil)
        default = ::Ai::ToolRules::Registry.default_permission_of(
          tool_name, mcp_tools: mcp_tools, first_party_tools: first_party_tools
        )

        ::Ai::ToolRules::Permissions.background_effective(default, fail_closed: true) ==
          ::Ai::ToolRules::Permissions::DENY
      end

      # Built from the session's resolved surface, not its environment, so a surface the session's
      # own group degraded stays degraded. Pass the environment through if the surface flags outlive GA.
      #
      # @param surface [Symbol, String] the surface resolved for the session's own group
      # @param namespace [Namespace] another group whose rules also apply
      # @return [Symbol, String] the surface for that group, by its own rollout flags
      def self.retarget(surface, namespace)
        if surface.to_s == BACKGROUND.to_s
          return BACKGROUND if Feature.enabled?(:duo_workflow_background_tool_governance, namespace.root_ancestor)

          return :ambient
        end

        if [LOCAL.to_s, *LOCAL_ENVIRONMENTS].include?(surface.to_s) &&
            !Feature.enabled?(:duo_workflow_local_tool_governance, namespace.root_ancestor)
          return UNGOVERNED
        end

        surface
      end

      def self.background_surface(environment, container, workflow_definition)
        return unless BACKGROUND_ENVIRONMENTS.include?(environment.to_s)

        BACKGROUND if governed_background_flow?(container, workflow_definition)
      end
      private_class_method :background_surface

      def self.governed_background_flow?(container, workflow_definition)
        flow = ::Ai::Catalog::FoundationalFlow.find_by_reference(workflow_definition.to_s)
        return false unless flow && ALLOWLISTED_FLOWS.include?(flow.foundational_flow_reference.split('/').first)

        Feature.enabled?(:duo_workflow_background_tool_governance, container&.root_ancestor)
      end
      private_class_method :governed_background_flow?

      # Local environments resolve as their own surface (local_access, not web_access).
      def self.local_surface(environment, container)
        env = environment.to_s
        return unless LOCAL_ENVIRONMENTS.include?(env)
        return UNGOVERNED unless Feature.enabled?(:duo_workflow_local_tool_governance, container&.root_ancestor)

        env.to_sym
      end
      private_class_method :local_surface
    end
  end
end
