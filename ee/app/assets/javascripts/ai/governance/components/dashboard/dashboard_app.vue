<script>
import { defineAsyncComponent } from 'vue';
import { GlSegmentedControl } from '@gitlab/ui';
import { __, s__, formatNumber, sprintf } from '~/locale';
import { formatDate } from '~/lib/utils/datetime_utility';
import { updateHistory } from '~/lib/utils/url_utility';
import { InternalEvents } from '~/tracking';
import glFeatureFlagsMixin from '~/vue_shared/mixins/gl_feature_flags_mixin';
import getAiGovernanceMetricsQuery from 'ee/ai/governance/graphql/queries/get_ai_governance_metrics.query.graphql';
import {
  AGENT_CLASS_ALL,
  AGENT_CLASS_INTERNAL_DAP,
  AGENT_CLASS_EXTERNAL,
  TIMEFRAME_LAST_SEVEN_DAYS,
  TIMEFRAME_LAST_THIRTY_DAYS,
} from 'ee/ai/governance/constants';
import AuditTrailCard from './cards/audit_trail_card.vue';
import AgentInventoryCard from './cards/agent_inventory_card.vue';
import DeveloperActivityCard from './cards/developer_activity_card.vue';
import McpServerActivityCard from './cards/mcp_server_activity_card.vue';
import ProjectExposureCard from './cards/project_exposure_card.vue';
import SessionDistributionCard from './cards/session_distribution_card.vue';
import SkillguardCard from './cards/skillguard_card.vue';
import ToolCallsCard from './cards/tool_calls_card.vue';
import ToolCallsByRiskCard from './cards/tool_calls_by_risk_card.vue';
import SummaryMetricTile from './summary_metric_tile.vue';
import DashboardSection from './dashboard_section.vue';
import OverviewTile from './overview_tile.vue';
import TbcPanel from './tbc_panel.vue';

const VIEW_OBSERVATION = 'observation';
const VIEW_OPERATION = 'operation';

// Ids of the GA dashboard sections. The summary tiles scroll to them.
const SECTION_IDS = {
  agentActivity: 'ai-governance-agent-activity',
  userActivity: 'ai-governance-user-activity',
  aiSecurity: 'ai-governance-ai-security',
  mcpTools: 'ai-governance-mcp-tools',
  governance: 'ai-governance-policies',
};

// The open panel is kept on this page's history entry, not in the URL.
const PANEL_HISTORY_KEY = 'aiGovernanceSidePanel';

const DEFAULT_TIMEFRAME = TIMEFRAME_LAST_SEVEN_DAYS;
// Tiles whose change badge is a share of the previous period, as in the GA design;
// the agents tile keeps the count.
const PERCENT_DELTA_KEYS = ['sessions', 'tool-calls'];

// Fallback trend used only when there is no series yet (feature flag off or no
// data). Keeps the sparklines from collapsing before real data arrives.
const FALLBACK_TREND = [
  [1, 0],
  [2, 0],
];

// What each summary tile counts, in the words of the API field descriptions.
const HELP_TEXT = {
  agents: s__(
    'AiGovernance|Distinct AI agents with at least one session in the time range. Agentic Chat conversations are not counted.',
  ),
  sessions: s__(
    'AiGovernance|AI sessions started in the time range, including Agentic Chat conversations.',
  ),
  'tool-calls': s__('AiGovernance|Every tool call made by AI agents in the time range.'),
};

export default {
  name: 'AiGovernanceDashboardApp',
  i18n: {
    show: s__('AiGovernance|Show'),
    dateRange: s__('AiGovernance|Date range'),
    dashboardViews: s__('AiGovernance|Dashboard views'),
    agentActivity: s__('AiGovernance|Agent activity'),
    agentActivityDescription: s__(
      'AiGovernance|Which AI agents are connected, which projects are they working in, are those projects compliant, and are any agents associated with violations or blocks?',
    ),
    userActivity: s__('AiGovernance|User activity'),
    userActivityDescription: s__(
      'AiGovernance|Who are your most active users, which agents are they using, and are any of them associated with violations?',
    ),
    aiSecurity: s__('AiGovernance|AI security'),
    aiSecurityDescription: s__(
      'AiGovernance|Are your agents using any malicious or suspicious skills? If so, what happened, and where?',
    ),
    mcpTools: s__('AiGovernance|MCP & tools'),
    mcpToolsDescription: s__(
      'AiGovernance|Which MCP servers can your agents reach, and which tools do they rely on? Are any of them unsafe?',
    ),
    governance: s__('AiGovernance|How your AI is governed'),
    governanceDescription: s__(
      'AiGovernance|Which policies govern your AI agents, how often have they needed to enforce, and are your agents connected through GLab so their activity can be monitored?',
    ),
    projectCompliance: s__('AiGovernance|Project compliance'),
    projectComplianceDescription: s__(
      'AiGovernance|Projects that pass or fail each AI compliance framework.',
    ),
    usersToReview: s__('AiGovernance|Users to review'),
    usersToReviewDescription: s__(
      'AiGovernance|Users with the most sessions that contain violations or policy blocks.',
    ),
    mostRiskySkills: s__('AiGovernance|Most risky skills'),
    mcpServers: s__('AiGovernance|MCP servers'),
    toolCallsByRisk: s__('AiGovernance|Tool calls by risk'),
    mostCalledTools: s__('AiGovernance|Most called tools'),
    agentsByType: s__('AiGovernance|Agents by type'),
    governancePolicies: s__('AiGovernance|Governance policies'),
    governancePoliciesDescription: s__(
      'AiGovernance|Active AI governance policies and how often each one asked or blocked.',
    ),
    connectedWithGlab: s__('AiGovernance|Connected with GLab'),
    connectedWithGlabDescription: s__(
      'AiGovernance|Share of agent connections that go through GLab.',
    ),
  },
  sectionIds: SECTION_IDS,
  components: {
    GlSegmentedControl,
    AuditTrailCard,
    AgentInventoryCard,
    DeveloperActivityCard,
    McpServerActivityCard,
    ProjectExposureCard,
    SessionDistributionCard,
    SkillguardCard,
    ToolCallsCard,
    ToolCallsByRiskCard,
    SummaryMetricTile,
    DashboardSection,
    OverviewTile,
    TbcPanel,
    // Loaded only when a panel opens, so the dashboard does not carry it with the flag off.
    GovernanceSidePanel: defineAsyncComponent(
      () =>
        import(
          /* webpackChunkName: 'ai_governance_side_panel' */ '../side_panel/governance_side_panel.vue'
        ),
    ),
  },
  mixins: [glFeatureFlagsMixin(), InternalEvents.mixin()],
  inject: {
    projectId: { default: null },
    groupFullPath: { default: null },
    projectFullPath: { default: null },
  },
  provide() {
    return {
      // Null with the flag off, so the cards keep linking to the Audit events tab.
      openGovernancePanel: this.sidePanelsEnabled ? this.openPanel : null,
      aiGovernanceGaLayout: this.gaLayoutEnabled,
    };
  },
  apollo: {
    metrics: {
      query: getAiGovernanceMetricsQuery,
      variables() {
        return {
          groupFullPath: this.groupFullPath || '',
          projectFullPath: this.projectFullPath || '',
          isProject: this.isProjectMode,
          timeframe: this.timeframe,
          agentClass: this.agentClass,
          includeToolCalls: this.toolCallsEnabled,
        };
      },
      update(data) {
        const namespace = this.isProjectMode ? data.project : data.group;
        return namespace?.aiGovernanceMetrics || null;
      },
    },
  },
  data() {
    return {
      metrics: null,
      // Bound to the date-range control. Read by the metrics query, the delta
      // label and the cards that accept a timeframe.
      timeframe: DEFAULT_TIMEFRAME,
      // Null until the user picks one, so the default can follow the feature
      // flag. `data()` runs before computed properties, so glFeatures is not
      // readable here.
      selectedAgentClass: null,
      // Open side panel views, oldest first. Empty when the panel is closed.
      panelStack: [],
      // GA layout only: Observation shows activity, Operation shows how AI is governed.
      dashboardView: VIEW_OBSERVATION,
    };
  },
  computed: {
    isProjectMode() {
      return Boolean(this.projectId);
    },
    gaLayoutEnabled() {
      return Boolean(this.glFeatures.aiGovernanceDashboardGaLayout);
    },
    isObservationView() {
      return this.dashboardView === VIEW_OBSERVATION;
    },
    dashboardViewOptions() {
      return [
        { value: VIEW_OBSERVATION, text: s__('AiGovernance|Observation') },
        { value: VIEW_OPERATION, text: s__('AiGovernance|Operation') },
      ];
    },
    overviewTiles() {
      return [
        {
          id: 'agent-activity',
          title: s__('AiGovernance|Agent activity'),
          sectionId: SECTION_IDS.agentActivity,
          ...this.gaTileValue(this.metrics?.agents),
        },
        {
          id: 'user-activity',
          title: s__('AiGovernance|User activity'),
          sectionId: SECTION_IDS.userActivity,
        },
        {
          id: 'ai-security',
          title: s__('AiGovernance|AI security'),
          sectionId: SECTION_IDS.aiSecurity,
          deltaVariant: 'danger',
        },
        {
          id: 'mcp-tools',
          title: s__('AiGovernance|MCP & tools'),
          sectionId: SECTION_IDS.mcpTools,
          ...(this.toolCallsEnabled ? this.gaTileValue(this.metrics?.toolCalls, true) : {}),
        },
      ];
    },
    sidePanelsEnabled() {
      return Boolean(this.glFeatures.aiGovernanceDashboardSidePanels);
    },
    loading() {
      return this.$apollo.queries.metrics.loading;
    },
    // Gates the extra aggregate on the backend too: the resolver only queries
    // tool calls when the field is in the selection set.
    toolCallsEnabled() {
      return Boolean(this.glFeatures.aiGovernanceToolCalls);
    },
    connectedAgentsFilterEnabled() {
      return Boolean(this.glFeatures.aiGovernanceConnectedAgentsFilter);
    },
    // DAP-only until connected agent ingestion ships (19.5). Showing the
    // control with a single option keeps the segmentation visible and makes
    // the scope of the beta explicit.
    agentClassOptions() {
      // The GA design spells the agent classes out.
      const ga = this.gaLayoutEnabled;
      const dap = {
        value: AGENT_CLASS_INTERNAL_DAP,
        text: ga ? s__('AiGovernance|DAP agents') : s__('AiGovernance|DAP'),
      };

      if (!this.connectedAgentsFilterEnabled) {
        return [dap];
      }

      return [
        { value: AGENT_CLASS_ALL, text: ga ? __('All') : s__('AiGovernance|All agents') },
        dap,
        {
          value: AGENT_CLASS_EXTERNAL,
          text: ga ? s__('AiGovernance|Connected agents') : s__('AiGovernance|Connected'),
        },
      ];
    },
    timeframeOptions() {
      return [
        { value: TIMEFRAME_LAST_SEVEN_DAYS, text: s__('AiGovernance|Last 7 days') },
        { value: TIMEFRAME_LAST_THIRTY_DAYS, text: s__('AiGovernance|Last 30 days') },
      ];
    },
    defaultAgentClass() {
      return this.connectedAgentsFilterEnabled ? AGENT_CLASS_ALL : AGENT_CLASS_INTERNAL_DAP;
    },
    // Getter/setter so the unselected default tracks the feature flag.
    agentClass: {
      get() {
        return this.selectedAgentClass ?? this.defaultAgentClass;
      },
      set(value) {
        this.selectedAgentClass = value;
      },
    },
    summaryMetrics() {
      const tiles = [
        this.buildKpiTile(
          'agents',
          s__('AiGovernance|Total number of agents'),
          this.metrics?.agents,
        ),
        this.buildKpiTile(
          'sessions',
          s__('AiGovernance|Total number of agent sessions'),
          this.metrics?.sessions,
        ),
      ];

      if (this.toolCallsEnabled) {
        tiles.push(
          this.buildKpiTile(
            'tool-calls',
            s__('AiGovernance|Total number of tool calls'),
            this.metrics?.toolCalls,
          ),
        );
      }

      return tiles;
    },
    summaryGridClass() {
      return this.toolCallsEnabled
        ? '@sm/panel:gl-grid-cols-2 @lg/panel:gl-grid-cols-3'
        : '@sm/panel:gl-grid-cols-2';
    },
  },
  created() {
    if (this.sidePanelsEnabled) this.restorePanel();
  },
  mounted() {
    this.trackEvent('view_ai_governance_dashboard');
  },
  methods: {
    openPanel(view, props) {
      this.setPanelStack([{ view, props }]);
    },
    pushPanel(entry) {
      this.setPanelStack([...this.panelStack, entry]);
    },
    backPanel() {
      this.setPanelStack(this.panelStack.slice(0, -1));
    },
    closePanel() {
      this.setPanelStack([]);
    },
    // A refresh, or Back from "Open in full page", lands on the same history entry, so the
    // panel reopens as it was. Switching tabs starts a new entry, so other tabs never see it.
    restorePanel() {
      const stack = window.history.state?.[PANEL_HISTORY_KEY];
      if (Array.isArray(stack) && stack.length) this.panelStack = stack;
    },
    // `replace`, so moving through the panel adds no Back steps. A JSON copy, since history
    // cannot store Vue 3's reactive proxies.
    setPanelStack(stack) {
      this.panelStack = stack;
      updateHistory({
        state: {
          ...window.history.state,
          [PANEL_HISTORY_KEY]: stack.length ? JSON.parse(JSON.stringify(stack)) : undefined,
        },
        replace: true,
      });
    },
    // Called only from the controls, so the default on load is never counted.
    selectAgentClass(value) {
      if (value === this.agentClass) return;

      this.agentClass = value;
      this.trackFilterChange('agent_class', value);
    },
    selectTimeframe(value) {
      if (value === this.timeframe) return;

      this.timeframe = value;
      this.trackFilterChange('timeframe', value);
    },
    selectDashboardView(value) {
      if (value === this.dashboardView) return;

      this.dashboardView = value;
      this.trackFilterChange('dashboard_view', value);
    },
    // Value and change badge for a GA summary tile: the change is a percentage of the
    // previous period, without the period phrase, as in the GA design.
    gaTileValue(kpi, abbreviate = false) {
      if (!kpi) return {};

      const value = abbreviate
        ? formatNumber(kpi.count, { notation: 'compact', maximumFractionDigits: 1 })
        : formatNumber(kpi.count);
      const diff = kpi.count - kpi.previousCount;
      if (!kpi.previousCount || diff === 0) return { value };

      const percent = Math.abs(Math.round((diff / kpi.previousCount) * 100));
      // A change that rounds to 0% would show an arrow with no visible change.
      if (percent === 0) return { value };

      return {
        value,
        delta: `${formatNumber(percent)}%`,
        deltaDirection: diff > 0 ? 'up' : 'down',
      };
    },
    trackFilterChange(filter, value) {
      this.trackEvent('apply_filter_on_ai_governance_dashboard', {
        label: filter,
        property: value.toLowerCase(),
      });
    },
    // Signed change, as a percentage of the previous period for the tiles in
    // PERCENT_DELTA_KEYS. With no previous count, or when the share rounds to
    // zero, the count is shown instead, since the percentage would mislead.
    changeText(key, diff, previousCount) {
      if (PERCENT_DELTA_KEYS.includes(key) && previousCount > 0) {
        const percent = Math.round((diff / previousCount) * 100);
        if (percent !== 0) return `${percent > 0 ? '+' : ''}${formatNumber(percent)}%`;
      }
      return `${diff > 0 ? '+' : ''}${formatNumber(diff)}`;
    },
    // Change plus a period phrase for the selected timeframe, e.g. "+9 this week".
    deltaLabel(change) {
      const templates = {
        LAST_7_DAYS: s__('AiGovernance|%{change} this week'),
        LAST_30_DAYS: s__('AiGovernance|%{change} this month'),
      };
      return sprintf(templates[this.timeframe] || templates.LAST_7_DAYS, { change });
    },
    buildKpiTile(key, label, kpi) {
      const helpText = HELP_TEXT[key];
      if (!kpi) {
        return { key, label, helpText, value: '—', chartData: FALLBACK_TREND };
      }

      const diff = kpi.count - kpi.previousCount;
      let deltaDirection = 'neutral';
      if (diff > 0) deltaDirection = 'up';
      else if (diff < 0) deltaDirection = 'down';

      // Prefer the running total: a monotonic curve reads as growth, where the
      // per-bucket `trend` dips to zero on quiet days and looks like an outage.
      // Falls back to `trend` so the tile still renders if the field is absent.
      const series = kpi.cumulativeTrend?.length ? kpi.cumulativeTrend : kpi.trend || [];
      const chartData = series.map((point) => [
        formatDate(point.bucketStart, 'mmm d', false),
        point.count,
      ]);

      return {
        key,
        label,
        helpText,
        value: formatNumber(kpi.count),
        delta: diff === 0 ? '' : this.deltaLabel(this.changeText(key, diff, kpi.previousCount)),
        deltaDirection,
        chartData: chartData.length ? chartData : FALLBACK_TREND,
      };
    },
  },
};
</script>

<template>
  <div class="gl-mt-5">
    <div class="gl-mb-5 gl-flex gl-flex-wrap gl-items-center gl-gap-x-5 gl-gap-y-3">
      <div class="gl-flex gl-items-center gl-gap-3">
        <span
          id="ai-gov-agent-class-label"
          :class="gaLayoutEnabled ? 'gl-sr-only' : 'gl-text-subtle'"
          >{{ $options.i18n.show }}</span
        >
        <gl-segmented-control
          :value="agentClass"
          :options="agentClassOptions"
          aria-labelledby="ai-gov-agent-class-label"
          data-testid="agent-class-filter"
          @input="selectAgentClass"
        />
      </div>

      <div class="gl-flex gl-items-center">
        <span id="ai-gov-timeframe-label" class="gl-sr-only">{{ $options.i18n.dateRange }}</span>
        <gl-segmented-control
          :value="timeframe"
          :options="timeframeOptions"
          aria-labelledby="ai-gov-timeframe-label"
          data-testid="timeframe-filter"
          @input="selectTimeframe"
        />
      </div>

      <div v-if="gaLayoutEnabled" class="gl-ml-auto gl-flex gl-items-center gl-gap-3">
        <span id="ai-gov-dashboard-view-label" class="gl-font-bold">
          {{ $options.i18n.dashboardViews }}
        </span>
        <gl-segmented-control
          :value="dashboardView"
          :options="dashboardViewOptions"
          aria-labelledby="ai-gov-dashboard-view-label"
          data-testid="dashboard-view-filter"
          @input="selectDashboardView"
        />
      </div>
    </div>

    <template v-if="gaLayoutEnabled">
      <div v-if="isObservationView" data-testid="observation-view">
        <div
          class="gl-grid gl-grid-cols-1 gl-gap-5 @sm/panel:gl-grid-cols-2 @lg/panel:gl-grid-cols-4"
        >
          <overview-tile
            v-for="tile in overviewTiles"
            :key="tile.id"
            :title="tile.title"
            :value="tile.value"
            :delta="tile.delta"
            :delta-direction="tile.deltaDirection"
            :delta-variant="tile.deltaVariant"
            :section-id="tile.sectionId"
            :loading="loading"
            :data-testid="`overview-tile-${tile.id}`"
          />
        </div>

        <dashboard-section
          :id="$options.sectionIds.agentActivity"
          :title="$options.i18n.agentActivity"
          :description="$options.i18n.agentActivityDescription"
        >
          <session-distribution-card
            v-if="glFeatures.aiGovernanceDashboardCharts"
            :agent-class="agentClass"
            :timeframe="timeframe"
            data-testid="dashboard-card-session-distribution"
          />
          <tbc-panel v-else :title="$options.i18n.agentsByType" />
          <project-exposure-card
            :agent-class="agentClass"
            :timeframe="timeframe"
            data-testid="dashboard-card-project-exposure"
          />
          <tbc-panel
            :title="$options.i18n.projectCompliance"
            :description="$options.i18n.projectComplianceDescription"
            data-testid="tbc-panel-project-compliance"
          />
          <audit-trail-card
            :agent-class="agentClass"
            :timeframe="timeframe"
            class="@md/panel:gl-col-span-2 @lg/panel:gl-col-span-3"
            data-testid="dashboard-card-audit-trail"
          />
        </dashboard-section>

        <dashboard-section
          :id="$options.sectionIds.userActivity"
          :title="$options.i18n.userActivity"
          :description="$options.i18n.userActivityDescription"
          :columns="2"
        >
          <tbc-panel
            :title="$options.i18n.usersToReview"
            :description="$options.i18n.usersToReviewDescription"
            data-testid="tbc-panel-users-to-review"
          />
          <developer-activity-card
            :agent-class="agentClass"
            :timeframe="timeframe"
            data-testid="dashboard-card-developer-activity"
          />
        </dashboard-section>

        <dashboard-section
          :id="$options.sectionIds.aiSecurity"
          :title="$options.i18n.aiSecurity"
          :description="$options.i18n.aiSecurityDescription"
          :columns="1"
        >
          <skillguard-card
            v-if="glFeatures.aiGovernanceSkillguardWidget"
            data-testid="dashboard-card-skillguard"
          />
          <tbc-panel v-else :title="$options.i18n.mostRiskySkills" />
        </dashboard-section>

        <dashboard-section
          :id="$options.sectionIds.mcpTools"
          :title="$options.i18n.mcpTools"
          :description="$options.i18n.mcpToolsDescription"
        >
          <mcp-server-activity-card
            v-if="glFeatures.aiGovernanceMcpServerActivity"
            data-testid="dashboard-card-mcp-server-activity"
          />
          <tbc-panel v-else :title="$options.i18n.mcpServers" />
          <template v-if="toolCallsEnabled">
            <tool-calls-by-risk-card
              :agent-class="agentClass"
              :timeframe="timeframe"
              data-testid="dashboard-card-tool-calls-by-risk"
            />
            <tool-calls-card
              :agent-class="agentClass"
              :timeframe="timeframe"
              data-testid="dashboard-card-tool-calls"
            />
          </template>
          <template v-else>
            <tbc-panel :title="$options.i18n.toolCallsByRisk" />
            <tbc-panel :title="$options.i18n.mostCalledTools" />
          </template>
        </dashboard-section>
      </div>

      <dashboard-section
        v-else
        :id="$options.sectionIds.governance"
        :title="$options.i18n.governance"
        :description="$options.i18n.governanceDescription"
        class="!gl-mt-0"
        data-testid="operation-view"
      >
        <tbc-panel
          :title="$options.i18n.governancePolicies"
          :description="$options.i18n.governancePoliciesDescription"
          class="@lg/panel:gl-col-span-2"
          data-testid="tbc-panel-governance-policies"
        />
        <tbc-panel
          :title="$options.i18n.connectedWithGlab"
          :description="$options.i18n.connectedWithGlabDescription"
          data-testid="tbc-panel-connected-with-glab"
        />
      </dashboard-section>
    </template>

    <template v-else>
      <div class="gl-mb-5 gl-grid gl-grid-cols-1 gl-gap-5" :class="summaryGridClass">
        <summary-metric-tile
          v-for="metric in summaryMetrics"
          :key="metric.key"
          :data-testid="`summary-metric-${metric.key}`"
          :label="metric.label"
          :value="metric.value"
          :delta="metric.delta"
          :delta-direction="metric.deltaDirection"
          :chart-data="metric.chartData"
          :help-text="metric.helpText"
          :loading="loading"
        />
      </div>

      <div
        class="gl-grid gl-grid-cols-1 gl-gap-5 @md/panel:gl-grid-cols-2 @lg/panel:gl-grid-cols-3"
      >
        <agent-inventory-card
          :agent-class="agentClass"
          data-testid="dashboard-card-agent-inventory"
        />
        <session-distribution-card
          v-if="glFeatures.aiGovernanceDashboardCharts"
          :agent-class="agentClass"
          :timeframe="timeframe"
          data-testid="dashboard-card-session-distribution"
        />
        <audit-trail-card :agent-class="agentClass" data-testid="dashboard-card-audit-trail" />
        <developer-activity-card
          :agent-class="agentClass"
          :timeframe="timeframe"
          data-testid="dashboard-card-developer-activity"
        />
        <project-exposure-card
          :agent-class="agentClass"
          :timeframe="timeframe"
          data-testid="dashboard-card-project-exposure"
        />
        <skillguard-card
          v-if="glFeatures.aiGovernanceSkillguardWidget"
          data-testid="dashboard-card-skillguard"
        />
        <tool-calls-card
          v-if="toolCallsEnabled"
          :agent-class="agentClass"
          :timeframe="timeframe"
          data-testid="dashboard-card-tool-calls"
        />
        <tool-calls-by-risk-card
          v-if="toolCallsEnabled"
          :agent-class="agentClass"
          :timeframe="timeframe"
          data-testid="dashboard-card-tool-calls-by-risk"
        />
        <mcp-server-activity-card
          v-if="glFeatures.aiGovernanceMcpServerActivity"
          data-testid="dashboard-card-mcp-server-activity"
        />
      </div>
    </template>

    <governance-side-panel
      v-if="panelStack.length"
      :stack="panelStack"
      @push="pushPanel"
      @back="backPanel"
      @close="closePanel"
    />
  </div>
</template>
