import { __ } from '~/locale';
import { initVueApp } from '~/lib/utils/vue3compat/init_vue_app';
import { removeCookie, setCookie } from '~/lib/utils/common_utils';
import { hide as hideTooltip } from '~/tooltips';

const PANEL_SELECTOR = '.js-paneled-view';
const SIDEBAR_SELECTOR = '.js-panel-sidebar';
const RESIZER_SELECTOR = '.js-panel-sidebar-resizer';
const OPEN_TOGGLE_SELECTOR = '.js-panel-sidebar-toggle';
const OPEN_BUTTON_SELECTOR = '.js-panel-sidebar-open';
const CLOSE_BUTTON_SELECTOR = '.js-panel-sidebar-close';
const FOCUSABLE_SELECTOR = [
  'a[href]',
  'button:not([disabled])',
  'input:not([disabled])',
  'select:not([disabled])',
  'textarea:not([disabled])',
  '[tabindex]:not([tabindex="-1"])',
].join(',');

// Keep in sync with app/components/layouts/static_panel_component.rb
export const SIDEBAR_WIDTH_CSS_VAR = '--panel-sidebar-width';
export const SIDEBAR_COLLAPSED_CLASS = 'panel-sidebar-collapsed';
export const SIDEBAR_EXPANDED_CLASS = 'panel-sidebar-expanded';
export const SIDEBAR_REMEMBERED_OPEN_CLASS = 'panel-sidebar-remembered-open';
export const SIDEBAR_RESIZING_CLASS = 'panel-sidebar-resizing';
export const SIDEBAR_TRANSITIONS_CLASS = 'panel-sidebar-transitions';
export const SIDEBAR_STATE_CHANGE_EVENT = 'panel-sidebar:state-change';

const controllers = new WeakMap();
const pendingCollapsed = new WeakMap();

const isHidden = (el) => window.getComputedStyle(el).visibility === 'hidden';

/**
 * Whether the panel sidebar is collapsed, from its state class or, without one, from CSS.
 *
 * @param {HTMLElement} sidebarEl
 * @returns {Boolean}
 */
export const isPanelSidebarCollapsed = (sidebarEl) =>
  controllers.get(sidebarEl)?.isCollapsed() ?? isHidden(sidebarEl);

/**
 * Opens or collapses the panel sidebar without remembering it, for example from Vue state.
 * Before `initPanelSidebar` runs, the state applies once it does.
 *
 * @param {HTMLElement} sidebarEl
 * @param {Boolean} collapsed
 */
export const setPanelSidebarCollapsed = (sidebarEl, collapsed) => {
  const controller = controllers.get(sidebarEl);
  if (controller) {
    controller.setCollapsed(collapsed);
  } else {
    pendingCollapsed.set(sidebarEl, collapsed);
  }
};

const SIDEBAR_STATE_CLASSES = [
  SIDEBAR_COLLAPSED_CLASS,
  SIDEBAR_EXPANDED_CLASS,
  SIDEBAR_REMEMBERED_OPEN_CLASS,
];

const getStateClass = (el) =>
  SIDEBAR_STATE_CLASSES.find((cls) => el.classList.contains(cls)) ?? null;

/**
 * Wires up the open and close buttons of the panel sidebar.
 *
 * Below `lg` the sidebar overlays the content (see layouts/panel.scss). An open overlay
 * closes on Escape, on a click outside it, and when the panel gets narrower, without
 * remembering that. While it is open, Tab keeps focus inside it.
 *
 * @param {HTMLElement} panelEl
 * @param {HTMLElement} sidebarEl
 * @returns {Function} removes the listeners
 */
const initToggle = (panelEl, sidebarEl) => {
  const storageKey = sidebarEl.dataset.openStorageKey;
  const sidebarRegionEl = sidebarEl.parentElement;
  const getOpenButton = () => panelEl.querySelector(OPEN_BUTTON_SELECTOR);
  let stateClass = getStateClass(sidebarEl);

  const isOverlay = () => window.getComputedStyle(sidebarRegionEl).position === 'absolute';
  // An overlay is only open once a user opens it, the other open states close below `lg`
  const isOpenOverlay = () => stateClass === SIDEBAR_EXPANDED_CLASS && isOverlay();
  const isCollapsed = () =>
    stateClass === SIDEBAR_COLLAPSED_CLASS ||
    (stateClass !== SIDEBAR_EXPANDED_CLASS && isHidden(sidebarEl));

  let reportedCollapsed = null;
  const reportState = (collapsed) => {
    reportedCollapsed = collapsed;
    sidebarEl.dispatchEvent(new CustomEvent(SIDEBAR_STATE_CHANGE_EVENT, { detail: { collapsed } }));
  };
  // Without a state class, CSS opens or closes the sidebar when the panel crosses `lg` or `xl`
  const reportCssState = () => {
    const collapsed = isCollapsed();
    if (collapsed !== reportedCollapsed) reportState(collapsed);
  };

  const setCollapsed = (collapsed, { persist = false } = {}) => {
    if (persist && storageKey) setCookie(storageKey, !collapsed);

    const nextStateClass = collapsed ? SIDEBAR_COLLAPSED_CLASS : SIDEBAR_EXPANDED_CLASS;
    if (nextStateClass === stateClass) return;

    stateClass = nextStateClass;
    [sidebarEl, panelEl.querySelector(OPEN_TOGGLE_SELECTOR)].filter(Boolean).forEach((el) => {
      el.classList.remove(...SIDEBAR_STATE_CLASSES);
      el.classList.add(stateClass);
    });
    reportState(collapsed);
  };

  let cancelPendingFocus = () => {};

  // The open toggle slides in with the collapsing sidebar, so it takes focus (and shows its
  // focus tooltip) once the sidebar has collapsed
  const focusAfterCollapse = (el) => {
    const { transitionProperty, transitionDuration } = window.getComputedStyle(sidebarEl);
    if (transitionProperty === 'none' || !parseFloat(transitionDuration)) {
      el?.focus();
      return;
    }

    const onTransitionEnd = (event) => {
      if (event.target !== sidebarEl || event.propertyName !== 'width') return;

      cancelPendingFocus();
      el?.focus();
    };
    sidebarEl.addEventListener('transitionend', onTransitionEnd);
    cancelPendingFocus = () => sidebarEl.removeEventListener('transitionend', onTransitionEnd);
  };

  const onClick = (event) => {
    const openButtonEl = event.target.closest(OPEN_BUTTON_SELECTOR);
    const closeButtonEl = event.target.closest(CLOSE_BUTTON_SELECTOR);
    if (!openButtonEl && !closeButtonEl) return;

    hideTooltip(openButtonEl || closeButtonEl);
    cancelPendingFocus();

    if (openButtonEl) {
      setCollapsed(false, { persist: !isOverlay() });
      sidebarEl.querySelector(CLOSE_BUTTON_SELECTOR)?.focus();
    } else {
      setCollapsed(true, { persist: !isOverlay() });
      focusAfterCollapse(getOpenButton());
    }
  };
  panelEl.addEventListener('click', onClick);

  const onOutsideClick = (event) => {
    if (!isOpenOverlay()) return;
    // The path is captured at dispatch, so a click on a node that its handler removed still counts
    const path = event.composedPath();
    if (path.includes(sidebarEl) || event.target.closest?.(OPEN_BUTTON_SELECTOR)) return;

    cancelPendingFocus();
    setCollapsed(true);
  };
  document.addEventListener('click', onOutsideClick);

  const trapFocus = (event) => {
    const focusableEls = [...sidebarEl.querySelectorAll(FOCUSABLE_SELECTOR)].filter(
      (el) => el.getClientRects().length > 0,
    );
    if (!focusableEls.length) return;

    const firstEl = focusableEls[0];
    const lastEl = focusableEls[focusableEls.length - 1];
    const wrapToEl = event.shiftKey ? lastEl : firstEl;
    const edgeEl = event.shiftKey ? firstEl : lastEl;
    if (document.activeElement !== edgeEl) return;

    event.preventDefault();
    wrapToEl.focus();
  };

  const onKeydown = (event) => {
    if (!isOpenOverlay()) return;

    if (event.key === 'Escape') {
      cancelPendingFocus();
      setCollapsed(true);
      focusAfterCollapse(getOpenButton());
    } else if (event.key === 'Tab') {
      trapFocus(event);
    }
  };
  sidebarEl.addEventListener('keydown', onKeydown);

  controllers.set(sidebarEl, {
    setCollapsed,
    isCollapsed,
  });
  if (pendingCollapsed.has(sidebarEl)) {
    setCollapsed(pendingCollapsed.get(sidebarEl));
    pendingCollapsed.delete(sidebarEl);
  }
  reportedCollapsed = isCollapsed();

  let lastWidth = panelEl.clientWidth;
  const resizeObserver = new ResizeObserver(([entry]) => {
    const { width } = entry.contentRect;
    if (width === lastWidth) return;

    const narrower = width < lastWidth;
    lastWidth = width;
    if (narrower && isOpenOverlay()) setCollapsed(true);
    reportCssState();
  });
  resizeObserver.observe(panelEl);

  // A collapsing sidebar is hidden only once its transition ends
  const onTransitionEnd = (event) => {
    if (event.target === sidebarEl && event.propertyName === 'width') reportCssState();
  };
  sidebarEl.addEventListener('transitionend', onTransitionEnd);

  return () => {
    controllers.delete(sidebarEl);
    cancelPendingFocus();
    panelEl.removeEventListener('click', onClick);
    document.removeEventListener('click', onOutsideClick);
    sidebarEl.removeEventListener('keydown', onKeydown);
    sidebarEl.removeEventListener('transitionend', onTransitionEnd);
    resizeObserver.disconnect();
  };
};

const mountResizer = async (sidebarEl) => {
  const el = sidebarEl.querySelector(RESIZER_SELECTOR);
  if (!el) return;

  const { default: PanelSidebarResizer } =
    await import('~/vue_shared/components/panel_sidebar_resizer.vue');
  const { storageKey, width, defaultWidth, minWidth, maxWidth } = el.dataset;

  initVueApp({
    el,
    name: 'PanelSidebarResizerRoot',
    component: PanelSidebarResizer,
    props: {
      value: Number(width),
      defaultWidth: Number(defaultWidth),
      minWidth: Number(minWidth),
      maxWidth: Number(maxWidth),
      resizeLabel: __('Resize sidebar'),
    },
    events: {
      // A reset emits `null`, so the sidebar forgets the remembered width
      input: (newWidth) => {
        sidebarEl.style.setProperty(SIDEBAR_WIDTH_CSS_VAR, `${newWidth ?? defaultWidth}px`);
        if (!storageKey) return;

        if (newWidth === null) {
          removeCookie(storageKey);
        } else {
          setCookie(storageKey, Math.round(newWidth));
        }
      },
      'resize-start': () => sidebarEl.classList.add(SIDEBAR_RESIZING_CLASS),
      'resize-end': () => sidebarEl.classList.remove(SIDEBAR_RESIZING_CLASS),
    },
  });
};

/**
 * Wires up the panel sidebar that `Layouts::StaticPanelComponent` renders, if the page has one.
 *
 * @returns {Function} removes the listeners
 */
export default function initPanelSidebar() {
  const sidebarEl = document.querySelector(SIDEBAR_SELECTOR);
  const panelEl = sidebarEl?.closest(PANEL_SELECTOR);
  if (!panelEl) return () => {};

  const destroy = initToggle(panelEl, sidebarEl);
  mountResizer(sidebarEl);

  // Transitions start after the first paint, so the sidebar doesn't animate into its first state
  requestAnimationFrame(() => {
    [sidebarEl, panelEl.querySelector(OPEN_TOGGLE_SELECTOR)]
      .filter(Boolean)
      .forEach((el) => el.classList.add(SIDEBAR_TRANSITIONS_CLASS));
  });

  return destroy;
}
