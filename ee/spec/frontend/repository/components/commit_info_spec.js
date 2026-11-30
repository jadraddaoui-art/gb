import { GlSprintf } from '@gitlab/ui';
import { shallowMountExtended } from 'helpers/vue_test_utils_helper';
import CommitInfo from '~/repository/components/commit_info.vue';
import CommitAttribution from 'ee/commit/components/commit_attribution.vue';
import CommitSessionRow from 'ee/commit/components/commit_session_row.vue';

describe('CommitInfo (EE)', () => {
  let wrapper;

  const commit = {
    title: 'Commit title',
    titleHtml: 'Commit title html',
    message: 'Commit message',
    authoredDate: '2019-01-01',
    authorName: 'Test authorName',
    committerName: 'Jane Smith',
    author: { name: 'Test name', avatarUrl: 'https://test.com', webPath: '/test' },
  };

  const createComponent = ({ glFeatures = {} } = {}) => {
    wrapper = shallowMountExtended(CommitInfo, {
      propsData: { commit },
      provide: { glFeatures },
      stubs: { GlSprintf },
    });
  };

  const findUserLink = () => wrapper.findByText(commit.author.name);
  const findAttribution = () => wrapper.findComponent(CommitAttribution);
  const findSessionRow = () => wrapper.findComponent(CommitSessionRow);

  describe('when the commitAgentSessions flag is off', () => {
    beforeEach(() => {
      createComponent();
    });

    it('renders the author line', () => {
      expect(findUserLink().exists()).toBe(true);
      expect(findAttribution().exists()).toBe(false);
      expect(findSessionRow().exists()).toBe(false);
    });
  });

  describe('when the commitAgentSessions flag is on', () => {
    beforeEach(() => {
      createComponent({ glFeatures: { commitAgentSessions: true } });
    });

    it('renders the attribution and session row instead', () => {
      expect(findUserLink().exists()).toBe(false);
      expect(findAttribution().exists()).toBe(true);
      expect(findSessionRow().exists()).toBe(true);
    });

    it('wraps the line instead of truncating it, so the session row stays visible', () => {
      expect(wrapper.findByTestId('committer').classes()).not.toContain('gl-truncate');
    });
  });
});
