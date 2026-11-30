<script>
import { GlBadge, GlIcon, GlLink } from '@gitlab/ui';
import { s__, n__, sprintf, formatNumber } from '~/locale';
import getAiGovernanceToolCallsQuery from 'ee/ai/governance/graphql/queries/get_ai_governance_tool_calls.query.graphql';
import {
  ACTION_TYPE_BADGE_VARIANTS,
  AGENT_CLASS_ALL,
  TIMEFRAME_LAST_SEVEN_DAYS,
} from 'ee/ai/governance/constants';
import { auditEventsFilters, auditEventsHref, timeframeLabel } from 'ee/ai/governance/utils';
import glFeatureFlagsMixin from '~/vue_shared/mixins/gl_feature_flags_mixin';
import { PANEL_VIEW_AUDIT_EVENTS } from '../../side_panel/constants';
import DashboardListCard from './dashboard_list_card.vue';

export default {
  name: 'ToolCallsCard',
  components: {
    DashboardListCard,
    GlBadge,
    GlIcon,
    GlLink,
  },
  mixins: [glFeatureFlagsMixin()],
  inject: {
    // Set by the dashboard when the GA layout is on, to show the GA card titles.
    aiGovernanceGaLayout: { default: false },
    projectId: { default: null },
    groupFullPath: { default: null },
    projectFullPath: { default: null },
    openGovernancePanel: { default: null },
  },
  props: {
    agentClass: {
      type: String,
      required: false,
      default: AGENT_CLASS_ALL,
    },
    timeframe: {
      type: String,
      required: false,
      default: TIMEFRAME_LAST_SEVEN_DAYS,
    },
  },
  apollo: {
    toolCalls: {
      query: getAiGovernanceToolCallsQuery,
      variables() {
        return {
          groupFullPath: this.groupFullPath || '',
          projectFullPath: this.projectFullPath || '',
          isProject: this.isProjectMode,
          timeframe: this.timeframe,
          agentClass: this.agentClass,
        };
      },
      update(data) {
        this.hasError = false;
        const namespace = this.isProjectMode ? data.project : data.group;
        return namespace?.aiGovernanceToolCalls || { nodes: [], approximate: false };
      },
      error() {
        this.hasError = true;
      },
    },
  },
  data() {
    return {
      toolCalls: { nodes: [], approximate: false },
      hasError: false,
    };
  },
  computed: {
    timeframeSubtitle() {
      return timeframeLabel(this.timeframe);
    },
    cardTitle() {
      return this.aiGovernanceGaLayout ? this.$options.i18n.gaTitle : this.$options.i18n.title;
    },
    isProjectMode() {
      return Boolean(this.projectId);
    },
    loading() {
      return this.$apollo.queries.toolCalls.loading;
    },
    tools() {
      return (this.toolCalls?.nodes || []).map((tool) => {
        const filters = {
          ...(this.toolFilterEnabled && { toolName: tool.toolName }),
          agentClass: this.agentClass,
        };

        return {
          key: tool.toolName,
          name: tool.title || tool.toolName,
          actionType: tool.actionType,
          badgeVariant: ACTION_TYPE_BADGE_VARIANTS[tool.actionType],
          callsLabel: sprintf(
            n__('AiGovernance|%{count} call', 'AiGovernance|%{count} calls', tool.count),
            { count: formatNumber(tool.count) },
          ),
          filters: auditEventsFilters(this.timeframe, filters),
          href: auditEventsHref(this.timeframe, filters),
        };
      });
    },
    // Audit events only filters by tool on the sessions API and behind its flag, so without
    // them the row opens the report for the card's window and agent class.
    toolFilterEnabled() {
      return Boolean(
        this.glFeatures.aiGovernanceSessionsApi && this.glFeatures.aiGovernanceAuditEventsFilters,
      );
    },
    isApproximate() {
      return Boolean(this.toolCalls?.approximate);
    },
    isEmpty() {
      return !this.loading && !this.hasError && this.tools.length === 0;
    },
    errorText() {
      return this.hasError ? s__('AiGovernance|Failed to load tool calls.') : '';
    },
  },
  methods: {
    // The panel lists the sessions that called the tool. Without the tool filter it would
    // list every session, so the row keeps its link then.
    openTool(event, tool) {
      if (
        !this.openGovernancePanel ||
        !this.toolFilterEnabled ||
        event.metaKey ||
        event.ctrlKey ||
        event.shiftKey
      ) {
        return;
      }

      event.preventDefault();
      this.openGovernancePanel(PANEL_VIEW_AUDIT_EVENTS, {
        filters: tool.filters,
        title: tool.name,
      });
    },
  },
  i18n: {
    title: s__('AiGovernance|Top tools by calls'),
    gaTitle: s__('AiGovernance|Most called tools'),
    viewAll: s__('AiGovernance|View all tools in tool management'),
    empty: s__('AiGovernance|No tool calls in this period.'),
    approximate: s__('AiGovernance|Counts are approximate on this instance.'),
  },
  viewAllHref: '?tab=tool-management',
};
</script>

<template>
  <dashboard-list-card
    :title="cardTitle"
    :subtitle="timeframeSubtitle"
    :view-all-text="$options.i18n.viewAll"
    :view-all-href="$options.viewAllHref"
    :loading="loading"
    :error-text="errorText"
    :is-empty="isEmpty"
    :empty-text="$options.i18n.empty"
    tracking-label="top_tools"
  >
    <li
      v-for="tool in tools"
      :key="tool.key"
      class="gl-border-b gl-border-section last:gl-border-b-0"
    >
      <gl-link
        :href="tool.href"
        class="gl-flex gl-items-center gl-justify-between gl-gap-3 gl-p-4 gl-text-default hover:gl-bg-strong hover:gl-no-underline"
        data-testid="tool-call-row"
        data-event-tracking="click_card_link_on_ai_governance_dashboard"
        data-event-label="top_tools"
        data-event-property="row"
        @click="openTool($event, tool)"
      >
        <span class="gl-flex gl-min-w-0 gl-items-center gl-gap-2">
          <span class="gl-truncate gl-font-bold" data-testid="tool-name">{{ tool.name }}</span>
          <gl-badge
            v-if="tool.badgeVariant"
            :variant="tool.badgeVariant"
            class="gl-shrink-0"
            data-testid="tool-action-type"
          >
            {{ tool.actionType }}
          </gl-badge>
        </span>
        <span
          class="gl-flex gl-shrink-0 gl-items-center gl-gap-2 gl-text-sm gl-text-subtle"
          data-testid="tool-count"
        >
          {{ tool.callsLabel }}
          <gl-icon name="chevron-right" />
        </span>
      </gl-link>
    </li>
    <li
      v-if="isApproximate"
      class="gl-p-4 gl-text-sm gl-text-subtle"
      data-testid="approximate-note"
    >
      {{ $options.i18n.approximate }}
    </li>
  </dashboard-list-card>
</template>
