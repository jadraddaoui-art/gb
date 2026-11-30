import { setHTMLFixture, resetHTMLFixture } from 'helpers/fixtures';
import waitForPromises from 'helpers/wait_for_promises';
import { useMockResizeObserver } from 'helpers/mock_dom_observer';
import { initVueApp } from '~/lib/utils/vue3compat/init_vue_app';
import { getCookie, removeCookie } from '~/lib/utils/common_utils';
import initPanelSidebar, {
  SIDEBAR_COLLAPSED_CLASS,
  SIDEBAR_EXPANDED_CLASS,
  SIDEBAR_REMEMBERED_OPEN_CLASS,
  SIDEBAR_RESIZING_CLASS,
  SIDEBAR_TRANSITIONS_CLASS,
  SIDEBAR_WIDTH_CSS_VAR,
  SIDEBAR_STATE_CHANGE_EVENT,
  isPanelSidebarCollapsed,
  setPanelSidebarCollapsed,
} from '~/panel_sidebar';
import PanelSidebarResizer from '~/vue_shared/components/panel_sidebar_resizer.vue';
import { hide as hideTooltip } from '~/tooltips';

jest.mock('~/lib/utils/vue3compat/init_vue_app');
jest.mock('~/tooltips');

describe('panel_sidebar', () => {
  const { trigger: triggerResize } = useMockResizeObserver();

  const findPanel = () => document.querySelector('.js-paneled-view');
  const findPanelSidebar = () => document.querySelector('.panel-sidebar');
  const findSidebar = () => document.querySelector('.js-panel-sidebar');
  const findCloseButton = () => document.querySelector('.js-panel-sidebar-close');
  const findOpenToggle = () => document.querySelector('.js-panel-sidebar-toggle');
  const findOpenButton = () => document.querySelector('.js-panel-sidebar-open');

  const createFixture = ({ resizer = '', storageKey = '', stateClass = '' } = {}) => {
    setHTMLFixture(`
      <div class="js-paneled-view">
        <div class="panel-sidebar">
          <nav class="js-panel-sidebar ${stateClass}" data-open-storage-key="${storageKey}">
            <button class="js-panel-sidebar-close"></button>
            <a href="#" class="js-sidebar-link">Link</a>
            ${resizer}
          </nav>
        </div>
        <div class="panel-header">
          <div class="js-panel-header-inner">
            <div class="js-panel-sidebar-toggle ${stateClass}">
              <button class="js-panel-sidebar-open"></button>
            </div>
          </div>
        </div>
        <div class="panel-content">
          <a href="#" class="js-content-link">Content</a>
        </div>
      </div>
    `);
  };

  const findSidebarLink = () => document.querySelector('.js-sidebar-link');
  const findContentLink = () => document.querySelector('.js-content-link');

  const isCollapsed = () => findSidebar().classList.contains(SIDEBAR_COLLAPSED_CLASS);
  const isExpanded = () => findSidebar().classList.contains(SIDEBAR_EXPANDED_CLASS);

  let destroy;

  afterEach(() => {
    destroy?.();
    destroy = null;
    removeCookie('sidebar-open');
    removeCookie('sidebar-width');
    resetHTMLFixture();
  });

  it('does nothing without a panel sidebar', () => {
    setHTMLFixture('<div class="js-paneled-view"></div>');

    expect(() => initPanelSidebar()()).not.toThrow();
  });

  it('keeps the state the sidebar rendered with', () => {
    createFixture({ stateClass: SIDEBAR_REMEMBERED_OPEN_CLASS });
    destroy = initPanelSidebar();

    expect(findSidebar().classList).toContain(SIDEBAR_REMEMBERED_OPEN_CLASS);
  });

  it('enables transitions on the sidebar and the open toggle after the first paint', () => {
    jest.spyOn(window, 'requestAnimationFrame').mockImplementation((cb) => cb());
    createFixture();

    destroy = initPanelSidebar();

    expect(findSidebar().classList).toContain(SIDEBAR_TRANSITIONS_CLASS);
    expect(findOpenToggle().classList).toContain(SIDEBAR_TRANSITIONS_CLASS);
  });

  describe('toggle', () => {
    const init = ({ storageKey } = {}) => {
      createFixture({ storageKey });
      destroy = initPanelSidebar();
    };

    it('toggles without remembering it, without a storage key', () => {
      init();
      findOpenButton().click();

      expect(isExpanded()).toBe(true);
      expect(getCookie('sidebar-open')).toBeUndefined();
    });

    describe('with the toggle buttons', () => {
      beforeEach(() => {
        init({ storageKey: 'sidebar-open' });
      });

      it('sets the state on the open toggle too', () => {
        findOpenButton().click();

        expect(findOpenToggle().classList).toContain(SIDEBAR_EXPANDED_CLASS);

        findCloseButton().click();

        expect(findOpenToggle().classList).toContain(SIDEBAR_COLLAPSED_CLASS);
        expect(findOpenToggle().classList).not.toContain(SIDEBAR_EXPANDED_CLASS);
      });

      it('opens the sidebar, remembers it, and focuses the close button', () => {
        findOpenButton().click();

        expect(isExpanded()).toBe(true);
        expect(findOpenToggle().classList).toContain(SIDEBAR_EXPANDED_CLASS);
        expect(getCookie('sidebar-open')).toBe('true');
        expect(document.activeElement).toBe(findCloseButton());
      });

      it('closes the sidebar, remembers it, and focuses the open button', () => {
        findOpenButton().click();
        findCloseButton().click();

        expect(isCollapsed()).toBe(true);
        expect(getCookie('sidebar-open')).toBe('false');
        expect(document.activeElement).toBe(findOpenButton());
      });

      it('hides the tooltip of the clicked button', () => {
        findOpenButton().click();

        expect(hideTooltip).toHaveBeenCalledWith(findOpenButton());
      });

      describe('with transitions', () => {
        const endTransition = (propertyName) => {
          const event = new Event('transitionend');
          event.propertyName = propertyName;
          findSidebar().dispatchEvent(event);
        };

        beforeEach(() => {
          findOpenButton().click();
          findSidebar().style.transitionDuration = '0.2s';
          findCloseButton().click();
        });

        it('focuses the open button once the sidebar has collapsed', () => {
          expect(document.activeElement).toBe(findCloseButton());

          endTransition('visibility');

          expect(document.activeElement).toBe(findCloseButton());

          endTransition('width');

          expect(document.activeElement).toBe(findOpenButton());
        });

        it('focuses the open button right away when no transition runs', () => {
          findOpenButton().click();
          findSidebar().style.transitionProperty = 'none';
          findCloseButton().click();

          expect(document.activeElement).toBe(findOpenButton());
        });

        it('does not focus the open button when the sidebar opens again first', () => {
          findOpenButton().click();
          endTransition('width');

          expect(document.activeElement).toBe(findCloseButton());
        });
      });

      it('stops listening after destroy', () => {
        destroy();
        findOpenButton().click();

        expect(isExpanded()).toBe(false);
      });
    });

    describe('when the sidebar overlays the content', () => {
      const pressKey = (el, key, { shiftKey = false } = {}) => {
        const event = new KeyboardEvent('keydown', {
          key,
          shiftKey,
          bubbles: true,
          cancelable: true,
        });
        el.dispatchEvent(event);
        return event;
      };

      beforeEach(() => {
        init({ storageKey: 'sidebar-open' });
        findPanelSidebar().style.position = 'absolute';
        jest.spyOn(Element.prototype, 'getClientRects').mockReturnValue([{}]);
        findOpenButton().click();
      });

      it('opens with the open button without remembering it', () => {
        expect(isExpanded()).toBe(true);
        expect(getCookie('sidebar-open')).toBeUndefined();
      });

      it('closes with the close button without remembering it', () => {
        findCloseButton().click();

        expect(isCollapsed()).toBe(true);
        expect(getCookie('sidebar-open')).toBeUndefined();
      });

      it('closes the open sidebar when the panel gets narrower, without remembering it', () => {
        triggerResize(findPanel(), { entry: { contentRect: { width: 900 } } });
        triggerResize(findPanel(), { entry: { contentRect: { width: 800 } } });

        expect(isCollapsed()).toBe(true);
        expect(getCookie('sidebar-open')).toBeUndefined();
      });

      it('keeps the sidebar open when the panel gets wider', () => {
        triggerResize(findPanel(), { entry: { contentRect: { width: 900 } } });

        expect(isExpanded()).toBe(true);
      });

      it('keeps the sidebar open when only the panel height changes', () => {
        triggerResize(findPanel(), { entry: { contentRect: { width: 0 } } });

        expect(isExpanded()).toBe(true);
      });

      it('closes on Escape and focuses the open button, without remembering it', () => {
        pressKey(findSidebarLink(), 'Escape');

        expect(isCollapsed()).toBe(true);
        expect(document.activeElement).toBe(findOpenButton());
        expect(getCookie('sidebar-open')).toBeUndefined();
      });

      it('closes on a click outside of the sidebar', () => {
        findContentLink().click();

        expect(isCollapsed()).toBe(true);
        expect(getCookie('sidebar-open')).toBeUndefined();
      });

      it('stays open on a click inside the sidebar', () => {
        findSidebarLink().click();

        expect(isExpanded()).toBe(true);
      });

      it('stays open on a click inside the sidebar that removes the clicked element', () => {
        findSidebarLink().addEventListener('click', (event) => event.currentTarget.remove());
        findSidebarLink().click();

        expect(isExpanded()).toBe(true);
      });

      it('moves focus from the last to the first element on Tab', () => {
        findSidebarLink().focus();
        const event = pressKey(findSidebarLink(), 'Tab');

        expect(event.defaultPrevented).toBe(true);
        expect(document.activeElement).toBe(findCloseButton());
      });

      it('moves focus from the first to the last element on Shift+Tab', () => {
        findCloseButton().focus();
        const event = pressKey(findCloseButton(), 'Tab', { shiftKey: true });

        expect(event.defaultPrevented).toBe(true);
        expect(document.activeElement).toBe(findSidebarLink());
      });

      it('leaves Tab alone between the first and last element', () => {
        findCloseButton().focus();
        const event = pressKey(findCloseButton(), 'Tab');

        expect(event.defaultPrevented).toBe(false);
      });

      it('leaves Escape alone when the sidebar sits next to the content', () => {
        findPanelSidebar().style.position = '';
        pressKey(findSidebarLink(), 'Escape');

        expect(isExpanded()).toBe(true);
      });
    });
  });

  describe('state for Vue', () => {
    let onStateChange;

    beforeEach(() => {
      createFixture({ storageKey: 'sidebar-open' });
      onStateChange = jest.fn();
      findSidebar().addEventListener(SIDEBAR_STATE_CHANGE_EVENT, (event) =>
        onStateChange(event.detail),
      );
    });

    it('sets the state without remembering it, and reports it', () => {
      destroy = initPanelSidebar();
      setPanelSidebarCollapsed(findSidebar(), false);

      expect(isExpanded()).toBe(true);
      expect(isPanelSidebarCollapsed(findSidebar())).toBe(false);
      expect(getCookie('sidebar-open')).toBeUndefined();
      expect(onStateChange).toHaveBeenCalledWith({ collapsed: false });
    });

    it('applies a state set before the sidebar starts', () => {
      setPanelSidebarCollapsed(findSidebar(), true);
      destroy = initPanelSidebar();

      expect(isCollapsed()).toBe(true);
      expect(onStateChange).toHaveBeenCalledWith({ collapsed: true });
    });

    it('reports when users open or close the sidebar', () => {
      destroy = initPanelSidebar();
      findOpenButton().click();
      findCloseButton().click();

      expect(onStateChange.mock.calls).toEqual([[{ collapsed: false }], [{ collapsed: true }]]);
    });

    describe('when CSS opens or closes the sidebar', () => {
      beforeEach(() => {
        destroy = initPanelSidebar();
      });

      it('reports the change when the panel crosses a breakpoint', () => {
        findSidebar().style.visibility = 'hidden';
        triggerResize(findPanel(), { entry: { contentRect: { width: 900 } } });

        expect(onStateChange.mock.calls).toEqual([[{ collapsed: true }]]);

        findSidebar().style.visibility = '';
        triggerResize(findPanel(), { entry: { contentRect: { width: 1300 } } });

        expect(onStateChange.mock.calls).toEqual([[{ collapsed: true }], [{ collapsed: false }]]);
      });

      it('reports the change once the collapse transition ends', () => {
        triggerResize(findPanel(), { entry: { contentRect: { width: 900 } } });
        findSidebar().style.visibility = 'hidden';
        const event = new Event('transitionend');
        event.propertyName = 'width';
        findSidebar().dispatchEvent(event);

        expect(onStateChange).toHaveBeenCalledWith({ collapsed: true });
      });

      it('does not report an unchanged state', () => {
        triggerResize(findPanel(), { entry: { contentRect: { width: 900 } } });

        expect(onStateChange).not.toHaveBeenCalled();
      });
    });

    it('reads the state from CSS without a state class', () => {
      destroy = initPanelSidebar();
      findSidebar().style.visibility = 'hidden';

      expect(isPanelSidebarCollapsed(findSidebar())).toBe(true);
    });
  });

  describe('resizer', () => {
    const resizer = `<div class="js-panel-sidebar-resizer" data-storage-key="sidebar-width"
      data-width="300" data-default-width="220" data-min-width="200" data-max-width="600"></div>`;

    it('mounts the resizer with the options from the sidebar', async () => {
      createFixture({ resizer });

      destroy = initPanelSidebar();
      await waitForPromises();

      expect(initVueApp).toHaveBeenCalledWith(
        expect.objectContaining({
          el: document.querySelector('.js-panel-sidebar-resizer'),
          component: PanelSidebarResizer,
          props: {
            value: 300,
            defaultWidth: 220,
            minWidth: 200,
            maxWidth: 600,
            resizeLabel: 'Resize sidebar',
          },
        }),
      );
    });

    it('does not mount a resizer for a sidebar that is not resizable', async () => {
      createFixture();

      destroy = initPanelSidebar();
      await waitForPromises();

      expect(initVueApp).not.toHaveBeenCalled();
    });

    describe('when mounted', () => {
      const getEvents = () => initVueApp.mock.calls[0][0].events;

      beforeEach(async () => {
        createFixture({ resizer });

        destroy = initPanelSidebar();
        await waitForPromises();
      });

      it('sets and remembers the width', () => {
        getEvents().input(350);

        expect(findSidebar().style.getPropertyValue(SIDEBAR_WIDTH_CSS_VAR)).toBe('350px');
        expect(getCookie('sidebar-width')).toBe('350');
      });

      it('rounds a fractional width, so the server can read it', () => {
        getEvents().input(312.7273);

        expect(getCookie('sidebar-width')).toBe('313');
      });

      it('sets the default width and forgets the remembered one on reset', () => {
        getEvents().input(350);
        getEvents().input(null);

        expect(findSidebar().style.getPropertyValue(SIDEBAR_WIDTH_CSS_VAR)).toBe('220px');
        expect(getCookie('sidebar-width')).toBeUndefined();
      });

      it('marks the sidebar as resizing between resize start and end', () => {
        getEvents()['resize-start']();

        expect(findSidebar().classList).toContain(SIDEBAR_RESIZING_CLASS);

        getEvents()['resize-end']();

        expect(findSidebar().classList).not.toContain(SIDEBAR_RESIZING_CLASS);
      });
    });

    it('sets the width without remembering it, without a storage key', async () => {
      createFixture({ resizer: resizer.replace('data-storage-key="sidebar-width"', '') });

      destroy = initPanelSidebar();
      await waitForPromises();
      initVueApp.mock.calls[0][0].events.input(350);

      expect(findSidebar().style.getPropertyValue(SIDEBAR_WIDTH_CSS_VAR)).toBe('350px');
      expect(getCookie('sidebar-width')).toBeUndefined();
    });
  });
});
