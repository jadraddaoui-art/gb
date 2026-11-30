import { nextTick } from 'vue';
import { mount } from '@vue/test-utils';
import { MountingPortal } from 'portal-vue';
import { stubComponent } from 'helpers/stub_component';
import { setHTMLFixture, resetHTMLFixture } from 'helpers/fixtures';
import PanelSidebarPortal from '~/vue_shared/components/panel_sidebar_portal.vue';
import {
  SIDEBAR_STATE_CHANGE_EVENT,
  isPanelSidebarCollapsed,
  setPanelSidebarCollapsed,
} from '~/panel_sidebar';

jest.mock('~/panel_sidebar', () => ({
  ...jest.requireActual('~/panel_sidebar'),
  isPanelSidebarCollapsed: jest.fn(() => false),
  setPanelSidebarCollapsed: jest.fn(),
}));

const MountingPortalStub = stubComponent(MountingPortal);

describe('PanelSidebarPortal', () => {
  let wrapper;

  const findMountingPortals = () => wrapper.findAllComponents(MountingPortalStub);
  const $ = (selector) => document.querySelector(selector);

  const createComponent = async (
    slots = { default: 'Sidebar content', actions: 'Sidebar actions' },
    propsData = {},
  ) => {
    wrapper = mount(PanelSidebarPortal, {
      attachTo: $('#mount-here'),
      stubs: { MountingPortal: MountingPortalStub },
      slots,
      propsData,
    });
    await nextTick();
  };

  afterEach(() => {
    resetHTMLFixture();
  });

  describe('when the panel has no sidebar', () => {
    beforeEach(async () => {
      setHTMLFixture(`
        <div class="js-paneled-view">
          <div id="mount-here"></div>
        </div>
      `);
      await createComponent();
    });

    it('does not render a MountingPortal', () => {
      expect(findMountingPortals()).toHaveLength(0);
    });
  });

  describe('when the panel has a sidebar', () => {
    beforeEach(() => {
      setHTMLFixture(`
        <div class="js-paneled-view">
          <div class="js-panel-sidebar-actions" id="existing-id"></div>
          <div class="js-panel-sidebar-body"></div>
          <div id="mount-here"></div>
        </div>
      `);
    });

    it('portals the content to the sidebar body and the actions to the sidebar actions', async () => {
      await createComponent();

      const bodyId = $('.js-panel-sidebar-body').id;

      expect(bodyId).toMatch(/.+/);
      expect(findMountingPortals().wrappers.map((portal) => portal.attributes('mount-to'))).toEqual(
        [`#${bodyId}`, '#existing-id'],
      );
      expect(wrapper.text()).toContain('Sidebar content');
      expect(wrapper.text()).toContain('Sidebar actions');
    });

    it('does not render a MountingPortal for an empty slot', async () => {
      await createComponent({ default: 'Sidebar content' });

      expect(findMountingPortals()).toHaveLength(1);
    });
  });

  describe('collapsed state', () => {
    const slots = { default: 'Sidebar content' };
    const dispatchStateChange = (collapsed) =>
      $('.js-panel-sidebar').dispatchEvent(
        new CustomEvent(SIDEBAR_STATE_CHANGE_EVENT, { detail: { collapsed } }),
      );

    beforeEach(() => {
      setHTMLFixture(`
        <div class="js-paneled-view">
          <nav class="js-panel-sidebar">
            <div class="js-panel-sidebar-body"></div>
          </nav>
          <div id="mount-here"></div>
        </div>
      `);
      isPanelSidebarCollapsed.mockReturnValue(false);
    });

    it('emits the current state on mount without a collapsed prop', async () => {
      isPanelSidebarCollapsed.mockReturnValue(true);
      await createComponent(slots);

      expect(isPanelSidebarCollapsed).toHaveBeenCalledWith($('.js-panel-sidebar'));
      expect(wrapper.emitted('update:collapsed')).toEqual([[true]]);
    });

    it('applies the collapsed prop on mount and when it changes', async () => {
      await createComponent(slots, { collapsed: true });

      expect(setPanelSidebarCollapsed).toHaveBeenLastCalledWith($('.js-panel-sidebar'), true);

      isPanelSidebarCollapsed.mockReturnValue(true);
      await wrapper.setProps({ collapsed: false });

      expect(setPanelSidebarCollapsed).toHaveBeenLastCalledWith($('.js-panel-sidebar'), false);
    });

    it('does not apply a collapsed prop that matches the panel state', async () => {
      isPanelSidebarCollapsed.mockReturnValue(true);
      await createComponent(slots, { collapsed: true });

      expect(setPanelSidebarCollapsed).not.toHaveBeenCalled();
    });

    it('does not apply the state it emitted back to the panel', async () => {
      isPanelSidebarCollapsed.mockReturnValue(true);
      await createComponent(slots);
      await wrapper.setProps({ collapsed: true });

      expect(wrapper.emitted('update:collapsed')).toEqual([[true]]);
      expect(setPanelSidebarCollapsed).not.toHaveBeenCalled();
    });

    it('emits update:collapsed when the panel opens or closes the sidebar', async () => {
      await createComponent(slots, { collapsed: true });

      dispatchStateChange(false);

      expect(wrapper.emitted('update:collapsed')).toEqual([[false]]);
    });

    it('stops listening when destroyed', async () => {
      await createComponent(slots, { collapsed: true });
      wrapper.destroy();

      dispatchStateChange(false);

      expect(wrapper.emitted('update:collapsed')).toBeUndefined();
    });
  });
});
