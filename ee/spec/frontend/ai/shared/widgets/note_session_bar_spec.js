import { GlSprintf } from '@gitlab/ui';
import { shallowMountExtended } from 'helpers/vue_test_utils_helper';
import NoteSessionBar from 'ee/ai/shared/widgets/note_session_bar.vue';
import { eventHub, SHOW_SESSION } from 'ee/ai/events/panel';
import { getAgentStatusBorderClass } from 'ee/ai/duo_agents_platform/utils';

describe('NoteSessionBar component', () => {
  let wrapper;

  const createComponent = (props = {}) => {
    wrapper = shallowMountExtended(NoteSessionBar, {
      propsData: {
        agentName: 'Code Review',
        sessionId: 'gid://gitlab/DuoWorkflow/42',
        ...props,
      },
      stubs: { GlSprintf },
    });
  };

  const findBar = () => wrapper.findByTestId('note-session-bar');
  const findOpenSession = () => wrapper.findComponentByTestId('note-session-bar-open-session');
  const findCause = () => wrapper.findByTestId('note-session-bar-cause');
  const findViewSession = () => wrapper.findComponentByTestId('note-session-bar-view-session');
  const findStatusIcon = () => wrapper.findComponentByTestId('note-session-bar-status-icon');
  const findAnimatedText = () => wrapper.findComponentByTestId('note-session-bar-animated-text');
  const findText = () => wrapper.findByTestId('note-session-bar-text');

  describe.each([null, 'finished'])('when status is %s', (status) => {
    beforeEach(() => createComponent({ status }));

    it('does not render the bar', () => {
      expect(findBar().exists()).toBe(false);
    });
  });

  describe('when the bar is visible', () => {
    beforeEach(() => createComponent({ status: 'created' }));

    it('renders a "View session" link button with the session id in its aria-label', () => {
      expect(findViewSession().props('variant')).toBe('link');
      expect(findViewSession().text()).toBe('View session');
      expect(findViewSession().attributes('aria-label')).toBe('View session #42');
    });

    it('does not make the bar itself clickable', () => {
      expect(findBar().element.tagName).toBe('DIV');
    });

    describe('when "View session" is clicked', () => {
      beforeEach(() => {
        jest.spyOn(eventHub, '$emit');
        findViewSession().vm.$emit('click');
      });

      it('emits SHOW_SESSION with the numeric session id', () => {
        expect(eventHub.$emit).toHaveBeenCalledWith(SHOW_SESSION, { id: 42 });
      });
    });
  });

  const findMarginClasses = () =>
    findBar()
      .classes()
      .filter((c) => /^gl-m[trblxy]?-/.test(c));

  describe.each`
    status       | expectedProps
    ${'created'} | ${{ name: 'Code Review', messages: ['%{name} is getting started'] }}
    ${'running'} | ${{ name: 'Code Review', messages: [], autorotate: true }}
  `('when status is $status', ({ status, expectedProps }) => {
    beforeEach(() => createComponent({ status }));

    it('renders DuoAnimatedLoadingText with the matching messages', () => {
      expect(findAnimatedText().props()).toMatchObject(expectedProps);
    });

    it('does not show a status icon', () => {
      expect(findStatusIcon().exists()).toBe(false);
    });

    it('centers the animated text with the "View session" link', () => {
      expect(findAnimatedText().classes()).toContain('gl-flex');
      expect(findAnimatedText().element.parentElement.classList).toContain('gl-items-center');
    });

    it('lets "View session" wrap onto its own line', () => {
      expect(findAnimatedText().element.parentElement.classList).toContain('gl-flex-wrap');
    });

    it('renders the bar without a border or padding', () => {
      expect(findBar().classes()).not.toContain('gl-border-l');
      expect(findBar().classes()).not.toContain('gl-pl-3');
    });

    it('leaves outer spacing to the parent', () => {
      expect(findMarginClasses()).toEqual([]);
    });
  });

  describe.each`
    status                           | icon                  | variant      | phrase
    ${'paused'}                      | ${'status-paused'}    | ${'subtle'}  | ${'Code Review session is paused'}
    ${'input_required'}              | ${'status-alert'}     | ${'warning'} | ${'Code Review needs input'}
    ${'plan_approval_required'}      | ${'status-alert'}     | ${'warning'} | ${'Code Review needs input'}
    ${'tool_call_approval_required'} | ${'status-alert'}     | ${'warning'} | ${'Code Review needs input'}
    ${'failed'}                      | ${'error'}            | ${'danger'}  | ${'Code Review failed'}
    ${'stopped'}                     | ${'status-cancelled'} | ${'subtle'}  | ${'Code Review session was canceled'}
  `('when status is $status', ({ status, icon, variant, phrase }) => {
    beforeEach(() => createComponent({ status }));

    it(`shows the ${icon} icon with the ${variant} variant`, () => {
      expect(findStatusIcon().props()).toMatchObject({ name: icon, variant, size: 12 });
    });

    it('does not render DuoAnimatedLoadingText', () => {
      expect(findAnimatedText().exists()).toBe(false);
    });

    it('renders the agent name in bold within the status phrase', () => {
      expect(findText().find('strong').text()).toBe('Code Review');
      expect(findText().text()).toBe(phrase);
    });

    it('renders a left border in the status color, padded inside the border', () => {
      expect(findBar().classes()).toEqual(
        expect.arrayContaining([
          'gl-border-l',
          'gl-pl-3',
          getAgentStatusBorderClass(status.toUpperCase()),
        ]),
      );
    });

    it('leaves outer spacing to the parent', () => {
      expect(findMarginClasses()).toEqual([]);
    });
  });

  describe('when status is failed', () => {
    describe('with a failure cause', () => {
      beforeEach(() => createComponent({ status: 'failed', failureCause: 'Rate limit reached' }));

      it('renders the cause after the flow name and state', () => {
        expect(findText().text().replace(/\s+/g, ' ')).toBe(
          'Code Review failed · Rate limit reached',
        );
        expect(findCause().text()).toBe('Rate limit reached');
      });

      it('truncates the line so it stays on one row', () => {
        expect(findText().classes()).toContain('gl-truncate');
      });
    });

    describe.each([null, '', '   '])('with failure cause %j', (failureCause) => {
      beforeEach(() => createComponent({ status: 'failed', failureCause }));

      it('omits the cause', () => {
        expect(findCause().exists()).toBe(false);
        expect(findText().text()).toBe('Code Review failed');
      });
    });

    describe('click target', () => {
      beforeEach(() => {
        createComponent({ status: 'failed', failureCause: 'Rate limit reached' });
        jest.spyOn(eventHub, '$emit');
      });

      it('does not render a "View session" button', () => {
        expect(findViewSession().exists()).toBe(false);
      });

      it('makes the whole line a tertiary button', () => {
        expect(findOpenSession().props('category')).toBe('tertiary');
      });

      it('keeps the visible text in the accessible name by not overriding it with an aria-label', () => {
        expect(findOpenSession().attributes('aria-label')).toBeUndefined();
        expect(findOpenSession().text()).toContain('Code Review failed');
        expect(findOpenSession().text()).toContain('Rate limit reached');
        expect(findOpenSession().text()).toContain('View session #42');
      });

      it('emits SHOW_SESSION with the numeric session id on click', () => {
        findOpenSession().vm.$emit('click');

        expect(eventHub.$emit).toHaveBeenCalledWith(SHOW_SESSION, { id: 42 });
      });
    });
  });
});
