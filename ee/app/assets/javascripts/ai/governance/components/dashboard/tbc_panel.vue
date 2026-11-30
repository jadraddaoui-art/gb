<script>
import { GlBadge, GlDashboardPanel } from '@gitlab/ui';

// Holds the place of a GA panel whose data source is not built yet, so the layout is final
// and each panel can be filled in by its own MR.
export default {
  name: 'TbcPanel',
  components: {
    GlBadge,
    GlDashboardPanel,
  },
  props: {
    title: {
      type: String,
      required: true,
    },
    description: {
      type: String,
      required: false,
      default: '',
    },
  },
};
</script>

<template>
  <gl-dashboard-panel :title="title" title-tag="h3" data-testid="tbc-panel">
    <template #body>
      <div
        class="gl-flex gl-min-h-20 gl-flex-col gl-items-center gl-justify-center gl-gap-3 gl-text-center"
      >
        <gl-badge variant="neutral">{{ s__('AiGovernance|TBC') }}</gl-badge>
        <p v-if="description" class="gl-m-0 gl-text-subtle">{{ description }}</p>
      </div>
    </template>
  </gl-dashboard-panel>
</template>
