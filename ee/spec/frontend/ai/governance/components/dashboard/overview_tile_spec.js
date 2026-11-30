import { GlDashboardPanel, GlIcon, GlLink } from '@gitlab/ui';
import { GlSingleStat } from '@gitlab/ui/src/charts';
import { shallowMountExtended } from 'helpers/vue_test_utils_helper';
import { RENDER_ALL_SLOTS_TEMPLATE, stubComponent } from 'helpers/stub_component';
import OverviewTile from 'ee/ai/governance/components/dashboard/overview_tile.vue';

const SECTION_ID = 'ai-governance-agent-activity';

describe('OverviewTile', () => {
  let wrapper;

  const createComponent = (props = {}) => {
    wrapper = shallowMountExtended(OverviewTile, {
      propsData: { title: 'Agent activity', sectionId: SECTION_ID, ...props },
      stubs: {
        GlDashboardPanel: stubComponent(GlDashboardPanel, { template: RENDER_ALL_SLOTS_TEMPLATE }),
      },
    });
  };

  const findTile = () => wrapper.findComponent(GlLink);
  const findPanel = () => wrapper.findComponent(GlDashboardPanel);
  const findStat = () => wrapper.findComponent(GlSingleStat);
  const findAlerts = () => wrapper.findAllByTestId('overview-tile-alert');
  const findAlertsTbc = () => wrapper.findByTestId('overview-tile-alerts-tbc');

  it('renders the title in a single stat inside a link to its section', () => {
    createComponent();

    expect(findPanel().props()).toMatchObject({ title: '', loading: false });
    expect(findStat().props()).toMatchObject({ title: 'Agent activity', shouldAnimate: false });
    expect(findStat().attributes('data-testid')).toBe('overview-tile-stat');
    expect(findTile().props()).toMatchObject({ href: `#${SECTION_ID}`, variant: 'unstyled' });
    expect(findTile().attributes()).toMatchObject({
      title: 'Go to Agent activity section',
      'data-testid': 'overview-tile',
    });
    // An aria-label would hide the value and alerts from screen readers.
    expect(findTile().attributes('aria-label')).toBeUndefined();
  });

  it('keeps an ampersand in the title as plain text in the link title', () => {
    createComponent({ title: 'MCP & tools' });

    expect(findTile().attributes('title')).toBe('Go to MCP & tools section');
  });

  it('passes the loading state to the panel', () => {
    createComponent({ loading: true });

    expect(findPanel().props('loading')).toBe(true);
  });

  it('shows TBC and no change when there is no value', () => {
    createComponent();

    expect(findStat().props()).toMatchObject({ value: 'TBC', metaText: '', metaIcon: '' });
  });

  it('shows the value', () => {
    createComponent({ value: '12' });

    expect(findStat().props('value')).toBe('12');
  });

  it.each`
    deltaDirection | deltaVariant | icon
    ${'up'}        | ${'info'}    | ${'arrow-up'}
    ${'down'}      | ${'danger'}  | ${'arrow-down'}
  `(
    'shows the change with the $deltaVariant variant and the $icon icon',
    ({ deltaDirection, deltaVariant, icon }) => {
      createComponent({ value: '12', delta: '50%', deltaDirection, deltaVariant });

      expect(findStat().props()).toMatchObject({
        value: '12',
        metaText: '50%',
        metaIcon: icon,
        variant: deltaVariant,
      });
    },
  );

  it('lists the alerts found in the section', () => {
    createComponent({
      alerts: [
        { key: 'violations', icon: 'warning', count: 3, text: 'violations' },
        { key: 'blocks', icon: 'cancel', count: 1, text: 'blocks' },
      ],
    });

    expect(findAlerts().wrappers.map((alert) => alert.text())).toEqual([
      '3 violations',
      '1 blocks',
    ]);
    expect(wrapper.findAllComponents(GlIcon).wrappers.map((i) => i.props('name'))).toEqual([
      'warning',
      'cancel',
    ]);
    expect(findAlertsTbc().exists()).toBe(false);
  });

  it('says the alerts are TBC when there are none', () => {
    createComponent();

    expect(findAlerts()).toHaveLength(0);
    expect(findAlertsTbc().text()).toBe('Alerts TBC');
  });

  describe('going to the section', () => {
    let section;

    beforeEach(() => {
      section = document.createElement('section');
      section.id = SECTION_ID;
      section.scrollIntoView = jest.fn();
      document.body.appendChild(section);
    });

    afterEach(() => {
      section.remove();
    });

    const clickTile = () => {
      const event = { preventDefault: jest.fn() };
      findTile().vm.$emit('click', event);
      return event;
    };

    it('scrolls smoothly to the section without changing the URL hash', () => {
      createComponent();

      const event = clickTile();

      expect(event.preventDefault).toHaveBeenCalled();
      expect(section.scrollIntoView).toHaveBeenCalledWith({ behavior: 'smooth' });
    });

    it('jumps to the section when the user prefers reduced motion', () => {
      jest.spyOn(window, 'matchMedia').mockReturnValue({ matches: true });
      createComponent();

      clickTile();

      expect(window.matchMedia).toHaveBeenCalledWith('(prefers-reduced-motion: reduce)');
      expect(section.scrollIntoView).toHaveBeenCalledWith({ behavior: 'auto' });
    });

    it('does nothing when the section is not on the page', () => {
      createComponent({ sectionId: 'missing-section' });

      clickTile();

      expect(section.scrollIntoView).not.toHaveBeenCalled();
    });
  });
});
