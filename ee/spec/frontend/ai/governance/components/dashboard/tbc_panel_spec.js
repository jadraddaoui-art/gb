import { GlBadge, GlDashboardPanel } from '@gitlab/ui';
import { shallowMountExtended } from 'helpers/vue_test_utils_helper';
import { RENDER_ALL_SLOTS_TEMPLATE, stubComponent } from 'helpers/stub_component';
import TbcPanel from 'ee/ai/governance/components/dashboard/tbc_panel.vue';

describe('TbcPanel', () => {
  let wrapper;

  const createComponent = (props = {}) => {
    wrapper = shallowMountExtended(TbcPanel, {
      propsData: { title: 'Project compliance', ...props },
      stubs: {
        GlDashboardPanel: stubComponent(GlDashboardPanel, { template: RENDER_ALL_SLOTS_TEMPLATE }),
      },
    });
  };

  const findPanel = () => wrapper.findComponent(GlDashboardPanel);
  const findBadge = () => wrapper.findComponent(GlBadge);
  const findDescription = () => wrapper.find('p');

  it('renders the title in a panel with a TBC badge', () => {
    createComponent();

    expect(findPanel().props()).toMatchObject({ title: 'Project compliance', titleTag: 'h3' });
    expect(findBadge().props('variant')).toBe('neutral');
    expect(findBadge().text()).toBe('TBC');
  });

  it('renders the description when given', () => {
    createComponent({ description: 'Projects that pass or fail each AI compliance framework.' });

    expect(findDescription().text()).toBe(
      'Projects that pass or fail each AI compliance framework.',
    );
  });

  it('renders no description by default', () => {
    createComponent();

    expect(findDescription().exists()).toBe(false);
  });
});
