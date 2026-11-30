<script>
import { sprintf, __ } from '~/locale';
import { joinPaths } from '~/lib/utils/url_utility';
import { loadMFEModule, buildGitLabContext } from '~/mfe_loader?vue3';
import { eventHub, SHOW_SESSION } from 'ee/ai/events/panel';
import {
  AGENTIC_CHAT_HISTORY_ROUTE,
  MFE_POC_ROUTE,
} from 'ee/ai/duo_agents_platform/router/constants';
import { safeRouterPush } from 'ee/ai/duo_agents_platform/utils/router_utils';

/**
 * Mounts the Duo Chat MFE remote into the AI panel slot.
 *
 * There is no HAML mount element, so it derives context from:
 *   - window.gon (user, feature flags, API config) — same source as the page
 *   - <meta name="csrf-token"> — CSRF for REST/GraphQL mutations
 *   - <html lang> — the locale
 *   - pageData: the Duo panel's data-* attributes (duoChatPanelData, provided by
 *     init_duo_panel.js) and the AiPanel props (projectId, namespaceId,
 *     resourceId). buildGitLabContext(document.body) also reads <body>'s
 *     data-*, but buildMfeContext() replaces that pageData, so none of it is sent.
 *
 * CSP note: local mode loads the bundled copy from this instance's own assets,
 * so no CSP change is needed. A server origin (MFE_SERVER_ORIGIN, development
 * only) is cross-origin and is allowed by allow_mfe_server_origin in
 * Gitlab::ContentSecurityPolicy::ConfigLoader.
 */
export default {
  name: 'DuoChatMfe',

  inject: {
    // Provided by init_duo_panel.js, as for the native chat's input actions.
    webSearchAllowedForGroup: { default: false },
    // The panel's data-* attributes, also from init_duo_panel.js.
    duoChatPanelData: { default: () => ({}) },
  },

  props: {
    userId: { type: String, required: false, default: null },
    projectId: { type: String, required: false, default: null },
    namespaceId: { type: String, required: false, default: null },
    rootNamespaceId: { type: String, required: false, default: null },
    resourceId: { type: String, required: false, default: null },
    mfeLocalMode: { type: Boolean, required: false, default: false },
    mfeServerOrigin: { type: String, required: false, default: null },
    // 'chat' opens the conversation in the DUO_CURRENT_WORKFLOW_STORAGE_KEY
    // sessionStorage entry, else a fresh chat. 'new' is the new-chat route, which
    // showView() leaves for 'chat'. The History tab is the native
    // DuoAgenticChatHistoryView, which writes that entry when a thread is selected.
    view: { type: String, required: false, default: 'chat' },
  },

  emits: ['change-title', 'change-subtitle'],

  data() {
    return {
      mfeUnmount: null,
    };
  },

  watch: {
    // The chat and new-chat routes resolve to the same DuoChatMfe component, so
    // vue-router reuses this instance across them. Re-mount the MFE so it
    // reflects the requested view.
    view() {
      this.showView();
    },
  },

  created() {
    // Bumped by unmountMfe(), so a remote load that finishes after a re-mount or
    // destroy sees a newer value and doesn't mount a second app.
    this.mfeLoadId = 0;
  },

  mounted() {
    // The MFE runs as a separate app and can't emit Vue events to us, so it
    // reports the panel header's title and subtitle via DOM CustomEvents that
    // bubble to the mount element. Forward them so the panel header updates.
    this.$refs.mfeMount?.addEventListener('duo-chat:title-change', this.onMfeTitleChange);
    this.$refs.mfeMount?.addEventListener('duo-chat:subtitle-change', this.onMfeSubtitleChange);
    // Navigation the native chat does itself: open a session (the start_flow
    // widget) and go back to the history list (an inactive thread).
    this.$refs.mfeMount?.addEventListener('duo-chat:show-session', this.onMfeShowSession);
    this.$refs.mfeMount?.addEventListener('duo-chat:show-history', this.onMfeShowHistory);
    this.showView();
  },

  beforeDestroy() {
    this.$refs.mfeMount?.removeEventListener('duo-chat:title-change', this.onMfeTitleChange);
    this.$refs.mfeMount?.removeEventListener('duo-chat:subtitle-change', this.onMfeSubtitleChange);
    this.$refs.mfeMount?.removeEventListener('duo-chat:show-session', this.onMfeShowSession);
    this.$refs.mfeMount?.removeEventListener('duo-chat:show-history', this.onMfeShowHistory);
    this.unmountMfe();
  },

  methods: {
    showView() {
      // The router guard has already cleared the stored thread for the new-chat route,
      // so the chat route opens a fresh chat. Leaving the new-chat route keeps a reload
      // from clearing the thread the MFE starts, and lets "New chat" navigate again.
      if (this.view === 'new') {
        this.$router.replace({ name: MFE_POC_ROUTE }).catch(() => {});
        return;
      }

      this.unmountMfe();
      this.mountMfe();
    },
    onMfeTitleChange(event) {
      this.$emit('change-title', event.detail?.title ?? null);
    },
    onMfeSubtitleChange(event) {
      this.$emit('change-subtitle', event.detail?.subtitle ?? '');
    },
    onMfeShowSession(event) {
      eventHub.$emit(SHOW_SESSION, { id: event.detail?.id });
    },
    onMfeShowHistory() {
      safeRouterPush(
        this.$router,
        { name: AGENTIC_CHAT_HISTORY_ROUTE },
        { component: 'DuoChatMfe' },
      ).catch(() => {});
    },
    buildMfeContext() {
      const context = buildGitLabContext(document.body);

      // pageData is the panel's data-* attributes, which the MFE's chat parses as
      // init_duo_panel.js does, not <body>'s: those carry numeric page ids, such as
      // data-namespace-id, where the chat expects GraphQL global IDs.
      return {
        ...context,
        pageData: {
          ...this.duoChatPanelData,
          ...(this.projectId && { projectId: this.projectId }),
          ...(this.namespaceId && { namespaceId: this.namespaceId }),
          ...(this.rootNamespaceId && { rootNamespaceId: this.rootNamespaceId }),
          ...(this.userId && { userId: this.userId }),
          ...(this.resourceId && { resourceId: this.resourceId }),
          // Tells the MFE which view to open on (chat / new).
          duoChatView: this.view,
          // Whether the group allows web search, for the input actions' toggle.
          webSearchAllowedForGroup: String(Boolean(this.webSearchAllowedForGroup)),
        },
      };
    },

    unmountMfe() {
      this.mfeLoadId += 1;
      if (this.mfeUnmount && this.$refs.mfeMount) {
        this.mfeUnmount(this.$refs.mfeMount);
      }
      this.mfeUnmount = null;
    },

    async mountMfe() {
      const el = this.$refs.mfeMount;
      if (!el) return;

      // No MFE source configured: skip loading so the Module Federation runtime
      // never errors to the console. The native chat path is used instead (see
      // AiPanel.showMfePocTab).
      if (!this.mfeLocalMode && !this.mfeServerOrigin) return;

      const loadId = this.mfeLoadId;
      const isStale = () => loadId !== this.mfeLoadId || !this.$refs.mfeMount;

      try {
        // Local mode serves the copy of @gitlab-mfe/duo-chat that webpack bundles
        // from node_modules (see copyFilesPatterns in config/webpack.constants.js).
        const mfeUrl = this.mfeLocalMode
          ? new URL(
              joinPaths(
                '/',
                // eslint-disable-next-line @gitlab/no-hardcoded-urls -- a static asset path, not a Rails route
                window.gon?.relative_url_root || '',
                process.env.MFE_DUO_CHAT_PUBLIC_PATH,
                'mf-manifest.json',
              ),
              window.location.origin,
            )
          : new URL('mf-manifest.json', this.mfeServerOrigin);
        const { mount, unmount } = await loadMFEModule({
          remoteUrl: mfeUrl.href,
          scopeName: 'mfe_duo_chat',
          modulePath: './DuoChatApp',
          // The development server origin is the only cross-origin remote allowed.
          allowedOrigins: this.mfeLocalMode ? [] : [mfeUrl.origin],
        });

        if (isStale()) return;

        this.mfeUnmount = unmount;
        mount(el, this.buildMfeContext());
      } catch (error) {
        // eslint-disable-next-line no-console
        console.error('[MFE Panel] Failed to mount DuoChat MFE:', error);
        if (!isStale()) {
          this.$refs.mfeMount.textContent = sprintf(__('MFE load failed: %{message}'), {
            message: error.message,
          });
        }
      }
    },
  },
};
</script>

<template>
  <div ref="mfeMount" class="gl-h-full gl-overflow-auto"></div>
</template>
