import { shallowMountExtended } from 'helpers/vue_test_utils_helper';
import UserMemoryApp from 'ee/ai/user_memory/components/user_memory_app.vue';
import MemoryGroupSelector from 'ee/ai/user_memory/components/memory_group_selector.vue';

describe('UserMemoryApp', () => {
  let wrapper;

  const createComponent = (props = {}) => {
    wrapper = shallowMountExtended(UserMemoryApp, { propsData: props });
  };

  const findSelector = () => wrapper.findComponent(MemoryGroupSelector);

  it('renders the app root', () => {
    createComponent();

    expect(wrapper.findByTestId('user-memory-app').exists()).toBe(true);
  });

  it('hides the group selector by default (self-managed)', () => {
    createComponent({ defaultGroupId: 'gid://gitlab/Group/22' });

    expect(findSelector().exists()).toBe(false);
  });

  it('passes the Default group to the group selector', () => {
    createComponent({ defaultGroupId: 'gid://gitlab/Group/1', showGroupSelector: true });

    expect(findSelector().props()).toEqual({ defaultGroupId: 'gid://gitlab/Group/1' });
  });
});
