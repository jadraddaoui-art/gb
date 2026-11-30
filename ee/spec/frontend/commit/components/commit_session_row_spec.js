import { GlIcon, GlSkeletonLoader } from '@gitlab/ui';
import { shallowMountExtended } from 'helpers/vue_test_utils_helper';
import { useMockInternalEventsTracking } from 'helpers/tracking_internal_events_helper';
import CommitSessionRow from 'ee/commit/components/commit_session_row.vue';
import { eventHub, SHOW_SESSION } from 'ee/ai/events/panel';
import { getChatPanelConfig } from 'ee/ai/utils/chat_panel_config';

jest.mock('ee/ai/utils/chat_panel_config');

const webPath = '/group/project/-/automate/agent-sessions/1';
const sessionsOf = (count) => ({
  count,
  nodes: Array.from({ length: count }, (_, index) => ({
    id: `gid://gitlab/Ai::DuoWorkflows::Workflow/${index + 1}`,
    webPath: index === 0 ? webPath : `/other/${index}`,
  })),
});

describe('CommitSessionRow', () => {
  let wrapper;

  const createComponent = (props = {}) => {
    wrapper = shallowMountExtended(CommitSessionRow, { propsData: props });
  };

  const findRow = () => wrapper.findComponentByTestId('commit-session-row');
  const findSkeleton = () => wrapper.findComponent(GlSkeletonLoader);
  const findSeparator = () => wrapper.findByTestId('commit-session-separator');

  it.each`
    count | label
    ${1}  | ${'Session'}
    ${3}  | ${'3 sessions'}
  `('links $label to the first session', ({ count, label }) => {
    createComponent({ sessions: sessionsOf(count) });

    expect(findRow().text()).toBe(label);
    expect(findRow().attributes('href')).toBe(webPath);
    expect(findRow().findComponent(GlIcon).props('name')).toBe('session-ai');
  });

  it.each`
    case                        | sessions
    ${'no sessions'}            | ${sessionsOf(0)}
    ${'missing sessions'}       | ${null}
    ${'a session with no path'} | ${{ count: 1, nodes: [{ id: '1', webPath: null }] }}
  `('renders nothing for $case', ({ sessions }) => {
    createComponent({ sessions, separated: true });

    expect(findRow().exists()).toBe(false);
    expect(findSeparator().exists()).toBe(false);
    expect(findSkeleton().exists()).toBe(false);
  });

  it.each`
    separated | exists
    ${false}  | ${false}
    ${true}   | ${true}
  `('shows a separator before the link: $exists', ({ separated, exists }) => {
    createComponent({ sessions: sessionsOf(1), separated });

    expect(findSeparator().exists()).toBe(exists);
  });

  it('renders a skeleton while loading', () => {
    createComponent({ sessions: sessionsOf(1), loading: true });

    expect(findSkeleton().exists()).toBe(true);
    expect(findRow().exists()).toBe(false);
  });

  describe('when clicked', () => {
    const { bindInternalEventDocument } = useMockInternalEventsTracking();

    const click = (eventInit = {}) => {
      const event = { preventDefault: jest.fn(), ...eventInit };
      findRow().vm.$emit('click', event);
      return event;
    };
    const expectLinkFollowed = (event) => {
      expect(event.preventDefault).not.toHaveBeenCalled();
      expect(eventHub.$emit).not.toHaveBeenCalled();
    };

    beforeEach(() => {
      jest.spyOn(eventHub, '$emit');
      getChatPanelConfig.mockReturnValue({});
    });

    describe.each([1, 3])('with %i sessions', (count) => {
      beforeEach(() => {
        createComponent({ sessions: sessionsOf(count) });
      });

      it('opens the first session in the Duo panel', () => {
        const event = click();

        expect(event.preventDefault).toHaveBeenCalled();
        expect(eventHub.$emit).toHaveBeenCalledWith(SHOW_SESSION, { id: 1 });
      });

      it.each(['metaKey', 'ctrlKey', 'shiftKey', 'altKey'])('follows the link with %s', (key) => {
        expectLinkFollowed(click({ [key]: true }));
      });

      it('does not track the click', () => {
        const { trackEventSpy } = bindInternalEventDocument(wrapper.element);

        click();

        expect(trackEventSpy).not.toHaveBeenCalled();
      });
    });

    describe('on pages without the Duo panel', () => {
      beforeEach(() => {
        getChatPanelConfig.mockReturnValue(null);
        createComponent({ sessions: sessionsOf(1) });
      });

      it('follows the link', () => {
        expectLinkFollowed(click());
      });
    });

    describe('when the session id is not numeric', () => {
      beforeEach(() => {
        createComponent({ sessions: { count: 1, nodes: [{ id: 'unknown', webPath }] } });
      });

      it('follows the link', () => {
        expectLinkFollowed(click());
      });
    });

    describe('with a tracking label', () => {
      let trackEventSpy;

      beforeEach(() => {
        createComponent({ sessions: sessionsOf(1), trackingLabel: 'repository_commits' });
        ({ trackEventSpy } = bindInternalEventDocument(wrapper.element));
      });

      it.each`
        case                  | eventInit
        ${'a plain click'}    | ${{}}
        ${'a modifier click'} | ${{ metaKey: true }}
      `('tracks $case with the label', ({ eventInit }) => {
        click(eventInit);

        expect(trackEventSpy).toHaveBeenCalledWith(
          'click_agent_session_link',
          { label: 'repository_commits' },
          undefined,
        );
      });
    });
  });
});
