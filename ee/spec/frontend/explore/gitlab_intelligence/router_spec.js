import { createRouter } from 'ee/explore/gitlab_intelligence/router';
import {
  EDIT_DASHBOARD_ROUTE_NAME,
  HOME_ROUTE_NAME,
  NEW_DASHBOARD_ROUTE_NAME,
} from 'ee/explore/gitlab_intelligence/constants';

describe('GitLab Intelligence router', () => {
  let router;

  beforeEach(() => {
    router = createRouter('/explore/gitlab-intelligence');
  });

  it('opens the home page at the root', async () => {
    await router.push('/').catch(() => {});

    expect(router.currentRoute.name).toBe(HOME_ROUTE_NAME);
  });

  it('opens the new dashboard page', async () => {
    await router.push('/dashboards/new');

    expect(router.currentRoute.name).toBe(NEW_DASHBOARD_ROUTE_NAME);
  });

  it('opens the edit dashboard page with the dashboard id', async () => {
    await router.push('/dashboards/7/edit');

    expect(router.currentRoute.name).toBe(EDIT_DASHBOARD_ROUTE_NAME);
    expect(router.currentRoute.params).toEqual({ id: '7' });
  });

  it('redirects unknown paths to the home page', async () => {
    await router.push('/unknown');

    expect(router.currentRoute.name).toBe(HOME_ROUTE_NAME);
    expect(router.currentRoute.path).toBe('/');
  });
});
