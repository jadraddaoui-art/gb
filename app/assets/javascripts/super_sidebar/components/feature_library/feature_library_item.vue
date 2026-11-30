<script>
import { GlBadge, GlButton, GlIcon, GlLink, GlTooltipDirective } from '@gitlab/ui';
import { sprintf, __, s__ } from '~/locale';
import { TIERS, ITEM_VARIANTS, LABEL_TYPE_ENHANCED } from './constants';

export default {
  name: 'FeatureLibraryItem',
  components: { GlBadge, GlButton, GlIcon, GlLink },
  directives: { GlTooltip: GlTooltipDirective },
  props: {
    supportsPins: {
      type: Boolean,
      required: false,
      default: false,
    },
    item: {
      type: Object,
      required: true,
    },
    pinned: {
      type: Boolean,
      required: false,
      default: false,
    },
    // Set when the row sits on an already-tinted surface, so the hover fill
    // stays visible against it instead of matching the section behind.
    solidBackground: {
      type: Boolean,
      required: false,
      default: false,
    },
    variant: {
      type: String,
      required: false,
      default: ITEM_VARIANTS.DEFAULT,
      validator: (value) => Object.values(ITEM_VARIANTS).includes(value),
    },
  },
  emits: ['pin-toggle', 'navigate', 'learn-more'],
  data() {
    return {
      descriptionTruncated: false,
    };
  },
  computed: {
    descriptionTooltip() {
      return this.descriptionTruncated ? this.item.description : '';
    },
    isExploreItem() {
      return this.variant === ITEM_VARIANTS.EXPLORE;
    },
    showPin() {
      return !this.isExploreItem && this.supportsPins;
    },
    titleHref() {
      return this.isExploreItem ? this.item.docs_url : this.item.link;
    },
    rowClasses() {
      const hoverClass = this.solidBackground ? 'hover:gl-bg-default' : 'hover:gl-bg-strong';

      return this.isExploreItem ? [hoverClass, 'gl-relative'] : hoverClass;
    },
    enhancedLabel() {
      return this.item.label?.type === LABEL_TYPE_ENHANCED ? this.item.label.text : '';
    },
    tierLabel() {
      // The server sends tierGated: false when the viewer's plan already includes the tier.
      if (this.item.tierGated === false) return '';

      switch (this.item.tier) {
        case TIERS.PREMIUM:
          return __('Premium');
        case TIERS.ULTIMATE:
          return __('Ultimate');
        case TIERS.ADD_ON:
          return __('Add-on');
        default:
          return '';
      }
    },
    learnMoreAriaLabel() {
      return sprintf(s__('FeatureLibrary|Learn more about %{title}'), { title: this.item.title });
    },
    pinAriaLabel() {
      return sprintf(s__('FeatureLibrary|Pin %{title}'), { title: this.item.title });
    },
    pinIconName() {
      return this.pinned ? 'thumbtack-solid' : 'thumbtack';
    },
    pinTooltipText() {
      return this.pinned ? s__('FeatureLibrary|Unpin') : s__('FeatureLibrary|Pin');
    },
  },
  methods: {
    // Measured on hover rather than with a ResizeObserver per row.
    checkDescriptionTruncated() {
      const el = this.$refs.description;
      this.descriptionTruncated = Boolean(el) && el.scrollWidth > el.clientWidth;
    },
    onPinClick() {
      this.$emit('pin-toggle', this.item.id, !this.pinned, this.item.title);
    },
    onTitleClick() {
      if (this.isExploreItem) {
        this.$emit('learn-more', this.item.id);
      } else {
        this.$emit('navigate', this.item.id);
      }
    },
    // eslint-disable-next-line vue/no-unused-properties -- invoked externally via this.$refs.searchResultItems in feature_library_modal.vue
    focus() {
      this.$refs.titleLink?.$el?.focus();
    },
  },
  exploreTitleClasses:
    "gl-mr-2 gl-text-lg gl-leading-24 !gl-no-underline focus-visible:gl-outline-none focus-visible:after:gl-rounded-lg focus-visible:after:gl-content-[''] focus-visible:after:gl-focus-inset",
};
</script>

<template>
  <li
    class="gl-flex gl-items-start gl-gap-3 gl-rounded-lg gl-px-3 gl-py-2"
    :class="rowClasses"
    @mouseenter="checkDescriptionTruncated"
  >
    <gl-icon :name="item.icon" class="gl-mt-2 gl-shrink-0 gl-text-subtle" />

    <!-- The title link stretches over this column only, so the pin action stays outside its
         click target. An explore row has no pin, so its link stretches over the whole row.
         The tooltip sits here because the link's overlay covers the description. -->
    <div
      v-gl-tooltip.hover="descriptionTooltip"
      class="gl-min-w-0 gl-grow"
      :class="!isExploreItem && 'gl-relative'"
      data-testid="feature-library-item-content"
    >
      <gl-link
        ref="titleLink"
        variant="meta"
        :href="titleHref"
        :target="isExploreItem ? '_blank' : null"
        :aria-label="isExploreItem ? learnMoreAriaLabel : null"
        class="gl-font-semibold gl-stretched-link"
        :class="isExploreItem ? $options.exploreTitleClasses : null"
        data-testid="feature-library-item-title"
        @click="onTitleClick"
      >
        {{ item.title }}
      </gl-link>
      <gl-badge
        v-if="isExploreItem && enhancedLabel"
        variant="info"
        data-testid="feature-library-item-badge"
      >
        {{ enhancedLabel }}
      </gl-badge>
      <p
        ref="description"
        data-testid="feature-library-item-description"
        class="gl-mb-0 gl-truncate gl-text-sm gl-text-subtle"
        :class="isExploreItem && 'gl-mt-1'"
      >
        {{ item.description }}
      </p>
    </div>

    <gl-badge
      v-if="!isExploreItem && tierLabel"
      variant="tier"
      class="gl-mt-2 gl-shrink-0"
      data-testid="feature-library-item-badge"
    >
      {{ tierLabel }}
    </gl-badge>

    <gl-button
      v-if="showPin"
      v-gl-tooltip.hover="pinTooltipText"
      category="tertiary"
      size="small"
      class="gl-mt-1 gl-shrink-0"
      :icon="pinIconName"
      :aria-label="pinAriaLabel"
      :aria-pressed="String(pinned)"
      @click="onPinClick"
    />
  </li>
</template>
