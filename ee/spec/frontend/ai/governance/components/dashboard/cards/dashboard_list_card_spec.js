import { GlAlert, GlCard, GlDashboardPanel, GlLoadingIcon } from '@gitlab/ui';
import { mountExtended } from 'helpers/vue_test_utils_helper';
import { RENDER_ALL_SLOTS_TEMPLATE, stubComponent } from 'helpers/stub_component';
import { useMockInternalEventsTracking } from 'helpers/tracking_internal_events_helper';
import DashboardListCard from 'ee/ai/governance/components/dashboard/cards/dashboard_list_card.vue';

const CARD_LINK_EVENT = 'click_card_link_on_ai_governance_dashboard';

describe('DashboardListCard', () => {
  let wrapper;

  const { bindInternalEventDocument } = useMockInternalEventsTracking();

  const createComponent = (props = {}, { provide = {}, slots = {}, stubs = {} } = {}) => {
    wrapper = mountExtended(DashboardListCard, {
      propsData: {
        title: 'Most recent sessions',
        viewAllText: 'View all audit logs',
        viewAllHref: '?tab=agent-artifacts',
        ...props,
      },
      provide,
      slots: {
        default: '<li data-testid="row">A row</li>',
        ...slots,
      },
      stubs,
    });
  };

  const findViewAllLink = () => wrapper.findByTestId('view-all-link');
  const findPanel = () => wrapper.findComponent(GlDashboardPanel);
  const findRow = () => wrapper.findByTestId('row');

  it('renders the title, the rows and the view-all link', () => {
    createComponent();

    expect(findPanel().exists()).toBe(false);
    expect(wrapper.find('h2').text()).toBe('Most recent sessions');
    expect(wrapper.findByTestId('row').exists()).toBe(true);
    expect(findViewAllLink().attributes('aria-label')).toBe('View all audit logs');
    expect(findViewAllLink().text()).toBe('View all');
    expect(findViewAllLink().attributes('href')).toBe('?tab=agent-artifacts');
  });

  it('renders no view-all link without an href', () => {
    createComponent({ viewAllHref: null });

    expect(findViewAllLink().exists()).toBe(false);
  });

  describe('with a tracking label', () => {
    beforeEach(() => {
      createComponent({ trackingLabel: 'audit_trail' });
    });

    it('marks the view-all link as a card link click for that card', () => {
      expect(findViewAllLink().attributes()).toMatchObject({
        'data-event-tracking': CARD_LINK_EVENT,
        'data-event-label': 'audit_trail',
        'data-event-property': 'view_all',
      });
    });

    it('tracks a click on the view-all link with the card label', () => {
      const { triggerEvent, trackEventSpy } = bindInternalEventDocument(wrapper.element);

      triggerEvent('[data-testid="view-all-link"]');

      expect(trackEventSpy).toHaveBeenCalledWith(CARD_LINK_EVENT, {
        label: 'audit_trail',
        property: 'view_all',
      });
    });
  });

  describe('without a tracking label', () => {
    beforeEach(() => {
      createComponent();
    });

    it('leaves the view-all link untracked', () => {
      const attributes = findViewAllLink().attributes();

      expect(attributes).not.toHaveProperty('data-event-tracking');
      expect(attributes).not.toHaveProperty('data-event-label');
      expect(attributes).not.toHaveProperty('data-event-property');
    });

    it('does not track a click on the view-all link', () => {
      const { triggerEvent, trackEventSpy } = bindInternalEventDocument(wrapper.element);

      triggerEvent('[data-testid="view-all-link"]');

      expect(trackEventSpy).not.toHaveBeenCalled();
    });
  });

  describe('with the GA layout', () => {
    const createGaComponent = (props = {}, options = {}) =>
      createComponent(props, {
        provide: { aiGovernanceGaLayout: true },
        stubs: {
          GlDashboardPanel: stubComponent(GlDashboardPanel, {
            template: RENDER_ALL_SLOTS_TEMPLATE,
          }),
        },
        ...options,
      });

    const findSlot = (name) => wrapper.findByTestId(`slot-${name}`);

    it('renders a dashboard panel with the title as an h3 instead of a card', () => {
      createGaComponent();

      expect(findPanel().attributes('data-testid')).toBe('dashboard-list-panel');
      expect(findPanel().props()).toMatchObject({ title: 'Most recent sessions', titleTag: 'h3' });
      expect(wrapper.findComponent(GlCard).exists()).toBe(false);
      expect(findSlot('body').find('[data-testid="row"]').exists()).toBe(true);
    });

    it('passes the subtitle to the panel', () => {
      createGaComponent({ subtitle: 'Last 30 days' });

      expect(findPanel().props('subtitle')).toBe('Last 30 days');
    });

    it('puts the title badge in the panel filters', () => {
      createGaComponent({}, { slots: { 'title-badge': '<span data-testid="badge">Beta</span>' } });

      expect(findSlot('filters').find('[data-testid="badge"]').exists()).toBe(true);
    });

    it('puts the tracked view-all link in the footer and leaves out the footnote', () => {
      createGaComponent({ footnote: 'Shows the last 180 days.', trackingLabel: 'audit_trail' });

      expect(wrapper.findByTestId('card-footnote').exists()).toBe(false);
      expect(findSlot('footer').find('[data-testid="view-all-link"]').attributes()).toMatchObject({
        href: '?tab=agent-artifacts',
        'aria-label': 'View all audit logs',
        'data-event-tracking': CARD_LINK_EVENT,
        'data-event-label': 'audit_trail',
        'data-event-property': 'view_all',
      });
    });

    it('renders no filters or footer when there is nothing to show', () => {
      createGaComponent({ viewAllHref: null });

      expect(findSlot('filters').exists()).toBe(false);
      expect(findSlot('footer').exists()).toBe(false);
    });

    it.each`
      state        | props                                   | find
      ${'loading'} | ${{ loading: true }}                    | ${() => wrapper.findComponent(GlLoadingIcon)}
      ${'error'}   | ${{ errorText: 'Failed' }}              | ${() => wrapper.findComponent(GlAlert)}
      ${'empty'}   | ${{ isEmpty: true, emptyText: 'None' }} | ${() => wrapper.findByTestId('empty-state')}
    `('shows the $state state instead of the rows', ({ props, find }) => {
      createGaComponent(props);

      expect(find().exists()).toBe(true);
      expect(findRow().exists()).toBe(false);
    });
  });
});
