import { GlCollapsibleListbox } from '@gitlab/ui';
import { shallowMountExtended } from 'helpers/vue_test_utils_helper';
import AgentActivityLogsToolbar from 'ee/ai/duo_agents_platform/pages/show/components/agent_activity_logs_toolbar.vue';

describe('AgentActivityLogsToolbar', () => {
  let wrapper;

  const createComponent = ({ props = {} } = {}) => {
    wrapper = shallowMountExtended(AgentActivityLogsToolbar, {
      propsData: { ...props },
    });
  };

  const findListbox = () => wrapper.findComponent(GlCollapsibleListbox);
  const findLabel = () => wrapper.findByTestId('message-kinds-label');

  describe('listbox', () => {
    beforeEach(() => createComponent());

    it('renders a multi-select of the message kinds', () => {
      expect(findListbox().props()).toMatchObject({
        multiple: true,
        selected: [],
        headerText: 'Filter by type',
        resetButtonLabel: 'Clear',
        icon: 'filter',
      });
      expect(findListbox().props('items')).toEqual([
        { value: 'PROMPT', text: 'User prompts' },
        { value: 'RESPONSE', text: 'AI responses' },
        { value: 'STEP', text: 'Intermediate steps' },
        { value: 'TOOL', text: 'Tool calls' },
      ]);
    });

    it('names the toggle with a visually hidden label', () => {
      expect(findLabel().text()).toBe('Filter by type');
      expect(findLabel().classes()).toContain('gl-sr-only');
      expect(findListbox().props('toggleAriaLabelledBy')).toBe(findLabel().attributes('id'));
    });

    it('emits kinds-change with the selection', () => {
      findListbox().vm.$emit('select', ['PROMPT', 'TOOL']);

      expect(wrapper.emitted('kinds-change')).toEqual([[['PROMPT', 'TOOL']]]);
    });

    it('emits kinds-change with no kinds on reset', () => {
      findListbox().vm.$emit('reset');

      expect(wrapper.emitted('kinds-change')).toEqual([[[]]]);
    });
  });

  describe.each`
    selectedKinds                             | toggleText
    ${[]}                                     | ${'All types'}
    ${['TOOL']}                               | ${'Tool calls'}
    ${['PROMPT', 'TOOL']}                     | ${'2 types'}
    ${['PROMPT', 'RESPONSE', 'STEP', 'TOOL']} | ${'All types'}
  `('with $selectedKinds selected', ({ selectedKinds, toggleText }) => {
    beforeEach(() => createComponent({ props: { selectedKinds } }));

    it(`marks the selection and reads "${toggleText}"`, () => {
      expect(findListbox().props('selected')).toEqual(selectedKinds);
      expect(findListbox().props('toggleText')).toBe(toggleText);
    });
  });
});
