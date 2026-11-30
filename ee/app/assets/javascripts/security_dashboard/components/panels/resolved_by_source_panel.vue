<script>
import ExtendedDashboardPanel from '~/vue_shared/components/customizable_dashboard/extended_dashboard_panel.vue';
import { formatDate, getDateInPast } from '~/lib/utils/datetime_utility';
import { readFromUrl, writeToUrl } from 'ee/security_dashboard/utils/panel_state_url_sync';
import projectVulnerabilitiesResolvedBySource from 'ee/security_dashboard/graphql/queries/project_vulnerabilities_resolved_by_source.query.graphql';
import groupVulnerabilitiesResolvedBySource from 'ee/security_dashboard/graphql/queries/group_vulnerabilities_resolved_by_source.query.graphql';
import organizationVulnerabilitiesResolvedBySource from 'ee/security_dashboard/graphql/queries/organization_vulnerabilities_resolved_by_source.query.graphql';
import ResolvedBySourceChart from '../charts/resolved_by_source_chart.vue';
import OverTimePeriodSelector from './over_time_period_selector.vue';

const PANEL_ID = 'vulnerabilitiesResolvedBySource';
const TIME_PERIOD_DEFAULT = 30;

const NAMESPACE_CONFIG = {
  project: {
    query: projectVulnerabilitiesResolvedBySource,
    pageLevelFilters: ['reportType', 'trackedRefIds'],
  },
  group: {
    query: groupVulnerabilitiesResolvedBySource,
    pageLevelFilters: ['reportType', 'projectId', 'securityAttributesFilters'],
  },
  organization: {
    query: organizationVulnerabilitiesResolvedBySource,
    pageLevelFilters: ['reportType', 'projectId'],
  },
};

export default {
  name: 'ResolvedBySourcePanel',
  components: {
    ExtendedDashboardPanel,
    OverTimePeriodSelector,
    ResolvedBySourceChart,
  },
  inject: { fullPath: { default: null } },
  props: {
    namespace: {
      type: String,
      required: true,
      validator: (value) => Object.keys(NAMESPACE_CONFIG).includes(value),
    },
    filters: {
      type: Object,
      required: true,
    },
  },
  data() {
    return {
      hasFetchError: false,
      resolvedBySource: [],
      selectedTimePeriod: readFromUrl({
        panelId: PANEL_ID,
        paramName: 'timePeriod',
        defaultValue: TIME_PERIOD_DEFAULT,
      }),
    };
  },
  apollo: {
    resolvedBySource: {
      query() {
        return this.config.query;
      },
      variables() {
        return this.queryVariables;
      },
      update(data) {
        this.hasFetchError = false;

        return data.namespace?.securityMetrics?.vulnerabilitiesResolvedBySource ?? [];
      },
      error() {
        this.hasFetchError = true;
      },
      watchLoading(isLoading) {
        if (isLoading) {
          this.hasFetchError = false;
        }
      },
    },
  },
  computed: {
    config() {
      return NAMESPACE_CONFIG[this.namespace];
    },
    queryVariables() {
      const today = new Date();
      const variables = {
        fullPath: this.fullPath,
        // The API counts `startDate` and `endDate` as part of the range,
        // so go back one day less to cover exactly selectedTimePeriod days.
        startDate: formatDate(getDateInPast(today, this.selectedTimePeriod - 1), 'isoDate'),
        endDate: formatDate(today, 'isoDate'),
      };

      this.config.pageLevelFilters
        .filter((filterKey) => this.filters[filterKey] !== undefined)
        .forEach((filterKey) => {
          variables[filterKey] = this.filters[filterKey];
        });

      return variables;
    },
  },
  watch: {
    selectedTimePeriod(value) {
      writeToUrl({
        panelId: PANEL_ID,
        paramName: 'timePeriod',
        value,
        defaultValue: TIME_PERIOD_DEFAULT,
      });
    },
  },
};
</script>

<template>
  <extended-dashboard-panel
    :title="s__('SecurityReports|Resolution breakdown')"
    :loading="$apollo.queries.resolvedBySource.loading"
    :show-alert-state="hasFetchError"
  >
    <template #filters>
      <over-time-period-selector v-model="selectedTimePeriod" />
    </template>
    <template #body>
      <p
        v-if="hasFetchError"
        class="gl-m-0 gl-flex gl-h-full gl-w-full gl-items-center gl-justify-center gl-p-0 gl-text-center"
        data-testid="resolved-by-source-error-state"
      >
        {{ __('Something went wrong. Please try again.') }}
      </p>
      <resolved-by-source-chart v-else :counts="resolvedBySource" class="gl-p-2" />
    </template>
  </extended-dashboard-panel>
</template>
