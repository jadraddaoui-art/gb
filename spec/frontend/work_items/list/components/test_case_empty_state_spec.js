import { GlEmptyState } from '@gitlab/ui';
import { shallowMount } from '@vue/test-utils';
import TestCaseEmptyState from '~/work_items/list/components/test_case_empty_state.vue';

describe('TestCaseEmptyState component', () => {
  let wrapper;

  const findGlEmptyState = () => wrapper.findComponent(GlEmptyState);

  beforeEach(() => {
    wrapper = shallowMount(TestCaseEmptyState);
  });

  it('renders empty state', () => {
    expect(findGlEmptyState().props()).toMatchObject({
      title: 'Improve quality with test cases',
      description:
        'Create testing scenarios by defining project conditions in your development platform.',
      illustrationName: 'empty-todos-md',
    });
  });
});
