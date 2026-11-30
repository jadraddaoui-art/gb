import { nextTick } from 'vue';
import { shallowMountExtended } from 'helpers/vue_test_utils_helper';
import waitForPromises from 'helpers/wait_for_promises';
import DuoHomeChatSurface from 'ee/duo_home/components/duo_home_chat_surface.vue';
import { createDuoHomeChatRouter } from 'ee/duo_home/chat_router';
import { duoChatGlobalState, CHAT_MODES } from 'ee/ai/state';
import { AGENTIC_CHAT_NEW_ROUTE } from 'ee/ai/duo_agents_platform/router/constants';

describe('DuoHomeChatSurface', () => {
  let router;

  const createComponent = () => {
    const chatConfiguration = {
      agenticTitle: 'GitLab Duo Agentic Chat',
      defaultProps: { isAgenticAvailable: true },
    };
    router = createDuoHomeChatRouter(chatConfiguration);
    shallowMountExtended(DuoHomeChatSurface, {
      router,
    });
  };

  afterEach(() => {
    duoChatGlobalState.chatMode = CHAT_MODES.CLASSIC;
  });

  it('starts a fresh agentic session on mount', async () => {
    createComponent();
    await waitForPromises();

    expect(router.currentRoute.name).toBe(AGENTIC_CHAT_NEW_ROUTE);
  });

  it('stays agentic whatever the stored panel chat mode says', async () => {
    duoChatGlobalState.chatMode = CHAT_MODES.CLASSIC;
    createComponent();
    await waitForPromises();

    expect(router.currentRoute.name).toBe(AGENTIC_CHAT_NEW_ROUTE);
  });

  it('ignores panel chat mode flips after mount: the embed is pinned agentic', async () => {
    duoChatGlobalState.chatMode = CHAT_MODES.AGENTIC;
    createComponent();
    await waitForPromises();

    duoChatGlobalState.chatMode = CHAT_MODES.CLASSIC;
    await nextTick();
    await waitForPromises();

    expect(router.currentRoute.name).toBe(AGENTIC_CHAT_NEW_ROUTE);
  });
});
