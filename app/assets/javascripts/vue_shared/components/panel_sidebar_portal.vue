<script>
import { MountingPortal } from 'portal-vue';
import { uniqueId } from 'lodash-es';
import { glSlotsMixin } from '~/lib/utils/vue3compat/gl_slots_mixin';
import {
  SIDEBAR_STATE_CHANGE_EVENT,
  isPanelSidebarCollapsed,
  setPanelSidebarCollapsed,
} from '~/panel_sidebar';

// The page declares the sidebar with `panel_sidebar` in HAML, so the panel renders it on the
// server. This only fills it.
export default {
  name: 'PanelSidebarPortal',
  components: {
    MountingPortal,
  },
  mixins: [glSlotsMixin],
  props: {
    // Supports `.sync` (`v-model:collapsed` in Vue 3). `null` leaves the state to the panel.
    collapsed: {
      type: Boolean,
      required: false,
      default: null,
    },
  },
  emits: ['update:collapsed'],
  data() {
    return {
      bodySelector: null,
      actionsSelector: null,
    };
  },
  watch: {
    collapsed(collapsed) {
      this.applyCollapsed(collapsed);
    },
  },
  mounted() {
    const panelView = this.$el.closest(this.$options.panelSelector);
    this.bodySelector = this.getTargetSelector(panelView, this.$options.bodySelector);
    this.actionsSelector = this.getTargetSelector(panelView, this.$options.actionsSelector);

    this.sidebarEl = panelView?.querySelector(this.$options.sidebarSelector);
    if (!this.sidebarEl) return;

    this.sidebarEl.addEventListener(SIDEBAR_STATE_CHANGE_EVENT, this.onStateChange);
    if (this.collapsed !== null) {
      this.applyCollapsed(this.collapsed);
    } else {
      this.$emit('update:collapsed', isPanelSidebarCollapsed(this.sidebarEl));
    }
  },
  beforeDestroy() {
    this.sidebarEl?.removeEventListener(SIDEBAR_STATE_CHANGE_EVENT, this.onStateChange);
  },
  methods: {
    // Applying the panel's own state would replace a state CSS drives with a fixed one
    applyCollapsed(collapsed) {
      if (!this.sidebarEl || collapsed === null) return;
      if (collapsed === isPanelSidebarCollapsed(this.sidebarEl)) return;

      setPanelSidebarCollapsed(this.sidebarEl, collapsed);
    },
    onStateChange({ detail: { collapsed } }) {
      if (collapsed !== this.collapsed) this.$emit('update:collapsed', collapsed);
    },
    getTargetSelector(panelView, selector) {
      const target = panelView?.querySelector(selector);
      if (!target) return null;

      if (!target.id) target.id = uniqueId('panel-sidebar-portal-target-');
      return `#${target.id}`;
    },
  },
  panelSelector: '.js-paneled-view',
  sidebarSelector: '.js-panel-sidebar',
  bodySelector: '.js-panel-sidebar-body',
  actionsSelector: '.js-panel-sidebar-actions',
};
</script>

<template>
  <div hidden>
    <mounting-portal v-if="bodySelector && glSlots().default" :mount-to="bodySelector" append>
      <template v-if="glSlots().default" #default><slot /></template>
    </mounting-portal>
    <mounting-portal v-if="actionsSelector && glSlots().actions" :mount-to="actionsSelector" append>
      <template v-if="glSlots().actions" #default><slot name="actions" /></template>
    </mounting-portal>
  </div>
</template>
