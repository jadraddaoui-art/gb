<script>
import { GlButton } from '@gitlab/ui';
import { removeSessionStorageValue } from '~/lib/utils/local_storage';
import { refreshCurrentPage } from '~/lib/utils/url_utility';
import { SIDE_PANEL_ROUTE_CONTEXT } from 'ee/ai/duo_agents_platform/constants';
import {
  clearRouteState,
  getHistoryStackKey,
  getStorageKey,
} from 'ee/ai/duo_agents_platform/utils/navigation_state';
import TanukiAiIcon from '../../shared/widgets/tanuki_ai_icon.vue';

export default {
  name: 'TrialPendingEmptyState',
  components: {
    GlButton,
    TanukiAiIcon,
  },
  mounted() {
    // Any reload would otherwise replay the saved blocked route, even once the trial has landed.
    clearRouteState(getStorageKey(SIDE_PANEL_ROUTE_CONTEXT));
    removeSessionStorageValue(getHistoryStackKey(SIDE_PANEL_ROUTE_CONTEXT));
  },
  methods: {
    refreshCurrentPage,
  },
};
</script>

<template>
  <div
    class="gl-flex gl-w-full gl-flex-col gl-items-start gl-gap-4"
    data-testid="trial-pending-empty-state"
  >
    <tanuki-ai-icon />

    <h2 class="gl-my-0 gl-text-size-h2">
      {{ s__('DuoAgenticChat|Your trial is being set up') }}
    </h2>
    <p class="gl-m-0 gl-text-subtle" data-testid="empty-state-text">
      {{
        s__(
          `DuoAgenticChat|This usually takes less than a minute. To use GitLab Duo, refresh the page. If your trial isn't ready yet, try again in a minute.`,
        )
      }}
    </p>
    <gl-button
      variant="confirm"
      category="primary"
      data-track-id="trial-pending-refresh"
      @click="refreshCurrentPage"
    >
      {{ s__('DuoAgenticChat|Refresh page') }}
    </gl-button>
  </div>
</template>
