<script>
import { GlCollapsibleListbox } from '@gitlab/ui';
import { uniqueId } from 'lodash-es';
import { n__, s__ } from '~/locale';
import { DUO_MESSAGE_KINDS } from 'ee/ai/duo_agents_platform/constants';

export default {
  name: 'AgentActivityLogsToolbar',
  components: {
    GlCollapsibleListbox,
  },
  props: {
    selectedKinds: {
      type: Array,
      required: false,
      default: () => [],
    },
  },
  emits: ['kinds-change'],
  data() {
    return { labelId: uniqueId('message-kinds-label-') };
  },
  computed: {
    toggleText() {
      const { length } = this.selectedKinds;

      if (length === 0 || length === DUO_MESSAGE_KINDS.length) {
        return s__('DuoAgentPlatform|All types');
      }

      if (length === 1) {
        return DUO_MESSAGE_KINDS.find(({ value }) => value === this.selectedKinds[0]).text;
      }

      return n__('DuoAgentPlatform|%d type', 'DuoAgentPlatform|%d types', length);
    },
  },
  methods: {
    onSelect(kinds) {
      this.$emit('kinds-change', kinds);
    },
  },
  DUO_MESSAGE_KINDS,
};
</script>

<template>
  <div class="gl-flex gl-justify-end" data-testid="activity-logs-toolbar">
    <span :id="labelId" class="gl-sr-only" data-testid="message-kinds-label">{{
      s__('DuoAgentPlatform|Filter by type')
    }}</span>
    <gl-collapsible-listbox
      :items="$options.DUO_MESSAGE_KINDS"
      :selected="selectedKinds"
      :toggle-text="toggleText"
      :toggle-aria-labelled-by="labelId"
      :header-text="s__('DuoAgentPlatform|Filter by type')"
      :reset-button-label="__('Clear')"
      icon="filter"
      size="small"
      multiple
      data-testid="message-kinds-listbox"
      @select="onSelect"
      @reset="onSelect([])"
    />
  </div>
</template>
