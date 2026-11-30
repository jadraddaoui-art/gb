import { setHTMLFixture, resetHTMLFixture } from 'helpers/fixtures';
import { initVueApp } from '~/lib/utils/vue3compat/init_vue_app';
import { initGitlabIntelligence } from 'ee/explore/gitlab_intelligence';
import GitlabIntelligenceApp from 'ee/explore/gitlab_intelligence/components/app.vue';
import { NEW_DASHBOARD_ROUTE_NAME } from 'ee/explore/gitlab_intelligence/constants';

jest.mock('~/lib/utils/vue3compat/init_vue_app', () => ({
  initVueApp: jest.fn(() => ({ mockApp: true })),
}));

describe('GitLab Intelligence index', () => {
  afterEach(() => {
    resetHTMLFixture();
  });

  it('does not mount without its element', () => {
    expect(initGitlabIntelligence()).toBe(false);
    expect(initVueApp).not.toHaveBeenCalled();
  });

  it('mounts the app with a router based at the page path', () => {
    setHTMLFixture(
      '<div id="js-explore-gitlab-intelligence" data-base-path="/explore/gitlab-intelligence"></div>',
    );

    expect(initGitlabIntelligence()).toEqual({ mockApp: true });

    const { component, router } = initVueApp.mock.calls[0][0];

    expect(component).toBe(GitlabIntelligenceApp);
    expect(router.resolve({ name: NEW_DASHBOARD_ROUTE_NAME }).href).toBe(
      '/explore/gitlab-intelligence/dashboards/new',
    );
  });
});
