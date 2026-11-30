import { GlLink, GlSprintf } from '@gitlab/ui';
import defaultAvatarUrl from 'images/no_avatar.png';
import { shallowMountExtended } from 'helpers/vue_test_utils_helper';
import CommitAttribution from 'ee/commit/components/commit_attribution.vue';
import TimeagoTooltip from '~/vue_shared/components/time_ago_tooltip.vue';
import UserAvatarImage from '~/vue_shared/components/user_avatar/user_avatar_image.vue';

const author = {
  name: 'Duo Developer',
  email: 'duo@example.com',
  date: '2025-01-10T10:00:00Z',
  avatarUrl: '/uploads/duo.png',
  webPath: '/duo-developer',
};
const committer = {
  name: 'Jane Doe',
  email: 'jane@example.com',
  date: '2026-01-10T10:00:00Z',
};
// Two hours after the authored date, so both read the same relative time.
const sameTimeAgoDate = '2025-01-10T12:00:00Z';

describe('CommitAttribution', () => {
  let wrapper;

  const createComponent = (props) => {
    wrapper = shallowMountExtended(CommitAttribution, {
      propsData: { author, committer, ...props },
      stubs: {
        GlSprintf,
        GlTruncate: { props: ['text'], template: '<span>{{ text }}</span>' },
      },
    });
  };

  const textOf = (finder) => finder.text().replace(/\s+/g, ' ');
  const findAttribution = () => wrapper.findByTestId('commit-attribution');
  const findAuthorName = () => wrapper.findByTestId('commit-author-name');
  const findCommitterName = () => wrapper.findByTestId('commit-committer-name');
  const findCommitterGroup = () => wrapper.findByTestId('commit-committer-group');
  const findAvatars = () => wrapper.findAllComponents(UserAvatarImage);
  const findTimes = () =>
    wrapper.findAllComponents(TimeagoTooltip).wrappers.map((time) => time.props('time'));

  describe('inline layout', () => {
    describe('when the committer is someone else', () => {
      beforeEach(() => {
        createComponent();
      });

      it('shows author and committer in one sentence with both times', () => {
        expect(textOf(findAttribution())).toBe('Duo Developer authored and Jane Doe committed');
        expect(findTimes()).toEqual([author.date, committer.date]);
      });

      it('keeps the committer and their time together, so a line breaks before the committer', () => {
        expect(textOf(findCommitterGroup())).toBe('Jane Doe committed');
        expect(findCommitterGroup().findComponent(TimeagoTooltip).props('time')).toBe(
          committer.date,
        );
      });

      it('links a name that has a profile as a meta link', () => {
        const link = findAuthorName().findComponent(GlLink);

        expect(link.attributes('href')).toBe('/duo-developer');
        expect(link.props('variant')).toBe('meta');
      });

      it('shows a name without a profile as text', () => {
        expect(findCommitterName().element.tagName).toBe('SPAN');
      });

      it('does not repeat the author avatar the page already shows', () => {
        expect(findAvatars()).toHaveLength(0);
      });
    });

    describe('when the committer has an avatar', () => {
      beforeEach(() => {
        createComponent({ committer: { ...committer, avatarUrl: '/uploads/jane.png' } });
      });

      it('shows it with an empty alt, since the name follows', () => {
        expect(findAvatars()).toHaveLength(1);
        expect(findAvatars().at(0).props()).toMatchObject({
          imgSrc: '/uploads/jane.png',
          imgAlt: '',
        });
      });
    });

    describe('when both times read the same', () => {
      beforeEach(() => {
        createComponent({ committer: { ...committer, date: sameTimeAgoDate } });
      });

      it('shows the committed time once, with the committer', () => {
        expect(textOf(findAttribution())).toBe('Duo Developer authored and Jane Doe committed');
        expect(findTimes()).toEqual([sameTimeAgoDate]);
        expect(findCommitterGroup().findComponent(TimeagoTooltip).exists()).toBe(true);
      });
    });

    describe.each`
      relative
      ${true}
      ${false}
    `('when a date cannot be parsed and relative times are $relative', ({ relative }) => {
      beforeEach(() => {
        window.gon = { ...window.gon, time_display_relative: relative };
        createComponent({
          author: { ...author, date: '+400000-01-01T00:00:00Z' },
          committer: { ...committer, date: '+300000-01-01T00:00:00Z' },
        });
      });

      it('shows both times', () => {
        expect(findTimes()).toEqual(['+400000-01-01T00:00:00Z', '+300000-01-01T00:00:00Z']);
      });
    });

    describe.each`
      case                                    | committerProps                             | showsCommitter
      ${'the same name and email'}            | ${{ ...author, date: committer.date }}     | ${false}
      ${'only the same name'}                 | ${{ ...committer, name: author.name }}     | ${true}
      ${'an email that differs only in case'} | ${{ ...author, email: 'DUO@example.com' }} | ${true}
    `('when the committer has $case', ({ committerProps, showsCommitter }) => {
      beforeEach(() => {
        createComponent({ committer: committerProps });
      });

      it(`${showsCommitter ? 'shows' : 'does not show'} the committer`, () => {
        expect(findCommitterName().exists()).toBe(showsCommitter);
      });
    });
  });

  describe('stacked layout', () => {
    const findAuthorRow = () => wrapper.findByTestId('commit-author-row');
    const findCommitterRow = () => wrapper.findByTestId('commit-committer-row');

    describe('when the committer is someone else', () => {
      beforeEach(() => {
        createComponent({ layout: 'stacked' });
      });

      it('shows one row per person with their time', () => {
        expect(textOf(findAuthorRow())).toBe('Duo Developer authored');
        expect(textOf(findCommitterRow())).toBe('Jane Doe committed');
        expect(findAuthorRow().findComponent(TimeagoTooltip).props('time')).toBe(author.date);
        expect(findCommitterRow().findComponent(TimeagoTooltip).props('time')).toBe(committer.date);
      });

      it('shows the author avatar with an empty alt, since the name follows', () => {
        expect(findAuthorRow().findComponent(UserAvatarImage).props()).toMatchObject({
          imgSrc: '/uploads/duo.png',
          imgAlt: '',
        });
      });

      it('shows the default avatar for a committer without one, so the names line up', () => {
        expect(findCommitterRow().findComponent(UserAvatarImage).props('imgSrc')).toBe(
          defaultAvatarUrl,
        );
      });
    });

    describe('when both times read the same', () => {
      beforeEach(() => {
        createComponent({ layout: 'stacked', committer: { ...committer, date: sameTimeAgoDate } });
      });

      it('shows the time only on the committer row', () => {
        expect(findAuthorRow().findComponent(TimeagoTooltip).exists()).toBe(false);
        expect(findCommitterRow().findComponent(TimeagoTooltip).props('time')).toBe(
          sameTimeAgoDate,
        );
      });
    });

    describe('when the author committed', () => {
      beforeEach(() => {
        createComponent({ layout: 'stacked', committer: { ...author } });
      });

      it('shows one row with the time', () => {
        expect(findAuthorRow().findComponent(TimeagoTooltip).exists()).toBe(true);
        expect(findCommitterRow().exists()).toBe(false);
      });
    });
  });
});
