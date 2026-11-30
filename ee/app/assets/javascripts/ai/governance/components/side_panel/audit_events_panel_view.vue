<script>
import AgentArtifactsFilteredSearch from 'ee/agent_artifacts/components/agent_artifacts_filtered_search.vue';
import AgentArtifactsTable from 'ee/agent_artifacts/components/agent_artifacts_table.vue';

export default {
  name: 'AuditEventsPanelView',
  components: {
    AgentArtifactsFilteredSearch,
    AgentArtifactsTable,
  },
  props: {
    filters: {
      type: Object,
      required: true,
    },
    // The GA drawer: no filter bar, and the drawer's columns.
    drawerLayout: {
      type: Boolean,
      required: false,
      default: false,
    },
  },
  emits: ['open-session'],
  data() {
    return {
      filter: {},
    };
  },
};
</script>

<template>
  <div>
    <!-- Hidden rather than removed in the drawer, so it still seeds the table's filter. -->
    <agent-artifacts-filtered-search
      v-show="!drawerLayout"
      :initial-filters="filters"
      @filter="filter = $event"
    />

    <agent-artifacts-table
      :class="{ 'gl-mt-5': !drawerLayout }"
      :filter="filter"
      :drawer-layout="drawerLayout"
      @row-click="$emit('open-session', $event)"
    />
  </div>
</template>
