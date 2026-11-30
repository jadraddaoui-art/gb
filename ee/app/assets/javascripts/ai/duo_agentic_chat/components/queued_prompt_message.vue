<script>
import { GlButton, GlTooltipDirective } from '@gitlab/ui';

export default {
  name: 'QueuedPromptMessage',
  components: {
    GlButton,
  },
  directives: {
    GlTooltip: GlTooltipDirective,
  },
  props: {
    content: {
      type: String,
      required: true,
    },
  },
  emits: ['remove'],
};
</script>
<template>
  <div class="gl-flex gl-flex-col gl-items-end" data-testid="queued-prompt-message">
    <div class="gl-flex gl-items-center gl-gap-2">
      <gl-button
        v-gl-tooltip
        category="tertiary"
        variant="default"
        icon="close"
        size="small"
        :title="__('Remove')"
        :aria-label="s__('DuoAgenticChat|Remove queued prompt')"
        data-testid="queued-prompt-remove-button"
        @click="$emit('remove')"
      />
      <div class="duo-chat-queued-message gl-rounded-2xl gl-p-4 gl-italic gl-break-anywhere">
        {{ content }}
      </div>
    </div>
    <span class="gl-mt-1 gl-text-sm gl-text-subtle" data-testid="queued-prompt-label">
      {{ s__('DuoAgenticChat|Queued') }}
    </span>
  </div>
</template>
