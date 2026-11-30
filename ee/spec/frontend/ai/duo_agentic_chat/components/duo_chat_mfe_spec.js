import { shallowMount } from '@vue/test-utils';
import waitForPromises from 'helpers/wait_for_promises';
import { loadMFEModule } from '~/mfe_loader?vue3';
import DuoChatMfe from 'ee/ai/duo_agentic_chat/components/duo_chat_mfe.vue';
import { eventHub, SHOW_SESSION } from 'ee/ai/events/panel';
import {
  AGENTIC_CHAT_HISTORY_ROUTE,
  MFE_POC_ROUTE,
} from 'ee/ai/duo_agents_platform/router/constants';
import { safeRouterPush } from 'ee/ai/duo_agents_platform/utils/router_utils';

const mockMount = jest.fn();
const mockUnmount = jest.fn();

jest.mock(
  '~/mfe_loader?vue3',
  () => ({
    loadMFEModule: jest.fn(() => Promise.resolve({ mount: mockMount, unmount: mockUnmount })),
    // <body>'s data-* attributes on a project page, with its numeric ids.
    buildGitLabContext: jest.fn(() => ({
      pageData: { page: 'projects:show', projectId: '7', namespaceId: '22' },
    })),
  }),
  { virtual: true },
);
jest.mock('ee/ai/events/panel', () => ({
  eventHub: { $emit: jest.fn() },
  SHOW_SESSION: 'showSession',
}));
jest.mock('ee/ai/duo_agents_platform/utils/router_utils', () => ({
  safeRouterPush: jest.fn(() => Promise.resolve()),
}));

describe('DuoChatMfe', () => {
  let wrapper;
  let router;

  const createComponent = ({ propsData = {}, provide = {} } = {}) => {
    wrapper = shallowMount(DuoChatMfe, {
      propsData: { mfeServerOrigin: 'https://mfe.test/', ...propsData },
      provide,
      mocks: { $router: router },
    });
  };

  beforeEach(() => {
    router = { replace: jest.fn(() => Promise.resolve()) };
  });

  const dispatch = (name, detail) =>
    wrapper.element.dispatchEvent(new CustomEvent(name, { detail, bubbles: true }));

  it("mounts the MFE with the panel's data, not the page's", async () => {
    createComponent({
      propsData: { projectId: 'gid://gitlab/Project/7' },
      provide: {
        webSearchAllowedForGroup: true,
        duoChatPanelData: { projectId: 'gid://gitlab/Project/7', trialActive: 'true' },
      },
    });
    await waitForPromises();

    expect(mockMount).toHaveBeenCalledWith(wrapper.element, {
      pageData: {
        projectId: 'gid://gitlab/Project/7',
        trialActive: 'true',
        duoChatView: 'chat',
        webSearchAllowedForGroup: 'true',
      },
    });
  });

  it("leaves out <body>'s numeric namespace id on a project page", async () => {
    createComponent({ propsData: { projectId: 'gid://gitlab/Project/7' } });
    await waitForPromises();

    expect(mockMount.mock.calls[0][1].pageData).not.toHaveProperty('namespaceId');
  });

  describe('on the new-chat route', () => {
    beforeEach(async () => {
      createComponent({ propsData: { view: 'new' } });
      await waitForPromises();
    });

    it('replaces the route with the chat route without mounting the MFE', () => {
      expect(router.replace).toHaveBeenCalledWith({ name: MFE_POC_ROUTE });
      expect(mockMount).not.toHaveBeenCalled();
    });

    it('mounts the chat view once the route changes', async () => {
      await wrapper.setProps({ view: 'chat' });
      await waitForPromises();

      expect(mockMount).toHaveBeenCalledWith(wrapper.element, {
        pageData: expect.objectContaining({ duoChatView: 'chat' }),
      });
    });
  });

  describe('when the view changes while the remote is still loading', () => {
    it('mounts only the latest load', async () => {
      const resolvers = [];
      const pendingLoad = () =>
        new Promise((resolve) => {
          resolvers.push(() => resolve({ mount: mockMount, unmount: mockUnmount }));
        });
      loadMFEModule.mockImplementationOnce(pendingLoad).mockImplementationOnce(pendingLoad);
      createComponent();
      await wrapper.setProps({ view: 'new' });
      await wrapper.setProps({ view: 'chat' });

      resolvers.forEach((resolve) => resolve());
      await waitForPromises();

      expect(loadMFEModule).toHaveBeenCalledTimes(2);
      expect(mockMount).toHaveBeenCalledTimes(1);
    });
  });

  describe('manifest URL', () => {
    const originalPublicPath = process.env.MFE_DUO_CHAT_PUBLIC_PATH;

    beforeEach(() => {
      process.env.MFE_DUO_CHAT_PUBLIC_PATH = '/assets/webpack/mfes/duo-chat-1.2.3/';
    });

    afterEach(() => {
      if (originalPublicPath === undefined) {
        delete process.env.MFE_DUO_CHAT_PUBLIC_PATH;
      } else {
        process.env.MFE_DUO_CHAT_PUBLIC_PATH = originalPublicPath;
      }
      window.gon = {};
    });

    it('loads the configured server origin', async () => {
      createComponent();
      await waitForPromises();

      expect(loadMFEModule).toHaveBeenCalledWith({
        remoteUrl: 'https://mfe.test/mf-manifest.json',
        scopeName: 'mfe_duo_chat',
        modulePath: './DuoChatApp',
        allowedOrigins: ['https://mfe.test'],
      });
    });

    it.each`
      relativeUrlRoot | path
      ${''}           | ${'/assets/webpack/mfes/duo-chat-1.2.3/mf-manifest.json'}
      ${'/gitlab'}    | ${'/gitlab/assets/webpack/mfes/duo-chat-1.2.3/mf-manifest.json'}
    `(
      'loads the bundled package in local mode with relative_url_root "$relativeUrlRoot"',
      async ({ relativeUrlRoot, path }) => {
        window.gon = { relative_url_root: relativeUrlRoot };
        createComponent({ propsData: { mfeLocalMode: true } });
        await waitForPromises();

        expect(loadMFEModule).toHaveBeenCalledWith({
          remoteUrl: `${window.location.origin}${path}`,
          scopeName: 'mfe_duo_chat',
          modulePath: './DuoChatApp',
          allowedOrigins: [],
        });
      },
    );
  });

  it('forwards the MFE title and subtitle to the panel header', async () => {
    createComponent();
    await waitForPromises();

    dispatch('duo-chat:title-change', { title: 'New chat' });
    dispatch('duo-chat:subtitle-change', { subtitle: 'GitLab Duo' });

    expect(wrapper.emitted('change-title')).toEqual([['New chat']]);
    expect(wrapper.emitted('change-subtitle')).toEqual([['GitLab Duo']]);
  });

  it('opens the session the MFE asks for', async () => {
    createComponent();
    await waitForPromises();

    dispatch('duo-chat:show-session', { id: 72 });

    expect(eventHub.$emit).toHaveBeenCalledWith(SHOW_SESSION, { id: 72 });
  });

  it('goes to the native history list when the MFE asks for it', async () => {
    createComponent();
    await waitForPromises();

    dispatch('duo-chat:show-history', {});

    expect(safeRouterPush).toHaveBeenCalledWith(
      router,
      { name: AGENTIC_CHAT_HISTORY_ROUTE },
      { component: 'DuoChatMfe' },
    );
  });

  it('unmounts the MFE when destroyed', async () => {
    createComponent();
    await waitForPromises();
    const { element } = wrapper;

    wrapper.destroy();

    expect(mockUnmount).toHaveBeenCalledWith(element);
  });
});
