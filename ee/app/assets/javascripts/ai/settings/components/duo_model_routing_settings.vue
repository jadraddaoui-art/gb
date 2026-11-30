<script>
import { GlBadge, GlButton, GlFormCheckbox, GlPopover } from '@gitlab/ui';

export default {
  name: 'DuoModelRoutingSettings',
  components: {
    GlBadge,
    GlButton,
    GlFormCheckbox,
    GlPopover,
  },
  props: {
    sectioned: {
      type: Boolean,
      required: false,
      default: false,
    },
    sectionedHeadingTag: {
      type: String,
      required: false,
      default: 'h3',
    },
    // `null` means the setting was never saved.
    autoModelRoutingEnabled: {
      type: Boolean,
      required: false,
      default: null,
    },
    experimentFeaturesEnabled: {
      type: Boolean,
      required: true,
    },
  },
  emits: ['change'],
  data() {
    return {
      // Turning Feature preview on saves Auto as on only when Feature preview
      // was off and Auto was never set, so compare against the loaded value.
      initialExperimentFeaturesEnabled: this.experimentFeaturesEnabled,
      localValue: null,
    };
  },
  computed: {
    checked() {
      if (!this.experimentFeaturesEnabled) return false;
      if (this.localValue !== null) return this.localValue;
      if (this.autoModelRoutingEnabled !== null) return this.autoModelRoutingEnabled;

      return !this.initialExperimentFeaturesEnabled;
    },
  },
  methods: {
    onChange(value) {
      this.localValue = value;
      this.$emit('change', value);
    },
  },
};
</script>
<template>
  <div>
    <component
      :is="sectioned ? sectionedHeadingTag : 'h2'"
      :class="sectioned ? 'gl-heading-5 gl-mb-2 gl-mt-6' : 'gl-heading-3 gl-mb-2 gl-mt-6'"
    >
      {{ s__('AiPowered|Model routing') }}
    </component>
    <p class="gl-text-subtle">
      {{ s__('AiPowered|Control how GitLab selects a model when a feature has no pinned model.') }}
    </p>
    <gl-form-checkbox
      :checked="checked"
      :disabled="!experimentFeaturesEnabled"
      data-testid="auto-model-routing-checkbox"
      @change="onChange"
    >
      <span class="gl-inline-flex gl-flex-wrap gl-items-center gl-gap-3">
        {{ s__('AiPowered|Allow auto model routing for GitLab Duo Developer') }}
        <gl-button
          id="auto-model-routing-help"
          variant="link"
          icon="question-o"
          :aria-label="s__('AiPowered|About auto model routing')"
          @click.prevent
        />
        <gl-badge variant="neutral">{{ __('Beta') }}</gl-badge>
      </span>
      <template #help>
        <span class="gl-block">
          {{
            s__(
              'AiPowered|GitLab routes each GitLab Duo Developer session to a suitable model. The model you select for GitLab Duo Developer is not affected.',
            )
          }}
        </span>
        <span
          v-if="!experimentFeaturesEnabled"
          class="gl-block"
          data-testid="auto-model-routing-feature-preview-hint"
        >
          {{
            s__('AiPowered|To use this feature, turn on experiment and beta GitLab Duo features.')
          }}
        </span>
      </template>
    </gl-form-checkbox>
    <gl-popover target="auto-model-routing-help" triggers="click blur">
      {{
        s__(
          'AiPowered|Allow GitLab to select and change models automatically for GitLab Duo Developer.',
        )
      }}
    </gl-popover>
  </div>
</template>
