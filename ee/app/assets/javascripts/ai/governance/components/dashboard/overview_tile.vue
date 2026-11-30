<script>
import { GlDashboardPanel, GlIcon, GlLink } from '@gitlab/ui';
import { GlSingleStat } from '@gitlab/ui/src/charts';
import { getScrollBehavior } from '~/lib/utils/scroll_utils';
import { s__, sprintf } from '~/locale';

const DELTA_ICON = { up: 'arrow-up', down: 'arrow-down' };

// One of the four summary tiles of the GA layout. The tile introduces a dashboard section:
// clicking it scrolls to that section, and the footer lists the problems found there.
export default {
  name: 'OverviewTile',
  components: {
    GlDashboardPanel,
    GlIcon,
    GlLink,
    GlSingleStat,
  },
  props: {
    title: {
      type: String,
      required: true,
    },
    value: {
      type: String,
      required: false,
      default: '',
    },
    delta: {
      type: String,
      required: false,
      default: '',
    },
    deltaDirection: {
      type: String,
      required: false,
      default: 'neutral',
      validator: (value) => ['up', 'down', 'neutral'].includes(value),
    },
    // A rise is good news on activity tiles (info) and bad news on the security tile (danger).
    deltaVariant: {
      type: String,
      required: false,
      default: 'info',
    },
    // [{ key, icon, count, text }]. Empty means the data source is not built yet (TBC).
    // Shown as plain text: the whole tile is a link, and links cannot nest.
    alerts: {
      type: Array,
      required: false,
      default: () => [],
    },
    sectionId: {
      type: String,
      required: true,
    },
    loading: {
      type: Boolean,
      required: false,
      default: false,
    },
  },
  computed: {
    deltaIcon() {
      return DELTA_ICON[this.deltaDirection];
    },
    displayValue() {
      return this.value || s__('AiGovernance|TBC');
    },
    // A title, not an aria-label, so screen readers read the value and alerts as the link text.
    linkLabel() {
      // A title attribute is plain text, so escaping would show '&amp;' in 'MCP & tools'.
      return sprintf(s__('AiGovernance|Go to %{title} section'), { title: this.title }, false);
    },
  },
  methods: {
    goToSection() {
      document.getElementById(this.sectionId)?.scrollIntoView({ behavior: getScrollBehavior() });
    },
  },
};
</script>

<template>
  <gl-link
    :href="`#${sectionId}`"
    variant="unstyled"
    class="gl-block gl-h-full gl-rounded-lg !gl-text-default !gl-no-underline focus-visible:gl-focus"
    :title="linkLabel"
    data-testid="overview-tile"
    @click.prevent="goToSection"
  >
    <gl-dashboard-panel :loading="loading" body-content-class="gl-pb-6" class="hover:gl-bg-subtle">
      <template #body>
        <gl-single-stat
          :title="title"
          :value="displayValue"
          :meta-text="delta"
          :meta-icon="delta ? deltaIcon : ''"
          :variant="deltaVariant"
          :should-animate="false"
          class="!gl-p-0"
          data-testid="overview-tile-stat"
        />
      </template>
      <template #footer>
        <div
          class="gl-border-t gl-flex gl-flex-wrap gl-gap-x-4 gl-gap-y-2 gl-pt-3"
          data-testid="overview-tile-alerts"
        >
          <span
            v-for="alert in alerts"
            :key="alert.key"
            class="gl-flex gl-items-center gl-gap-2"
            data-testid="overview-tile-alert"
          >
            <gl-icon :name="alert.icon" variant="danger" />
            <span>
              <span class="gl-font-bold">{{ alert.count }}</span> {{ alert.text }}
            </span>
          </span>
          <span v-if="!alerts.length" class="gl-text-subtle" data-testid="overview-tile-alerts-tbc">
            {{ s__('AiGovernance|Alerts TBC') }}
          </span>
        </div>
      </template>
    </gl-dashboard-panel>
  </gl-link>
</template>
