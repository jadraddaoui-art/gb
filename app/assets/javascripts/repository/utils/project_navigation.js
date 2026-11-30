import { __ } from '~/locale';
import { staticBreadcrumbs } from '~/lib/utils/breadcrumbs_state';
import { setActiveNavItem } from '~/super_sidebar/utils';

const OVERVIEW = 'overview';
const REPOSITORY = 'repository';

const NAV_ITEM_IDS = {
  [OVERVIEW]: 'project_overview',
  [REPOSITORY]: 'files',
};

const navigationScope = ({ name = '' }) => {
  if (name.startsWith('treePath') || name.startsWith('blobPath')) return REPOSITORY;
  if (name === 'projectRoot') return OVERVIEW;
  return null;
};

/**
 * Tree and blob pages server-render Code > Repository as active and a "Repository"
 * breadcrumb; the project overview doesn't. Returns an `afterEach` hook that updates
 * both when a client-side navigation crosses between them.
 *
 * @param {Object} router The repository router, to resolve the breadcrumb link
 * @returns {Function} An `afterEach` navigation hook
 */
export const createProjectNavigationHook = (router) => {
  // Unset until the first navigation, which the server already rendered.
  let currentScope;

  return (to) => {
    const scope = navigationScope(to);
    if (!scope || scope === currentScope) return;

    if (currentScope) {
      const { items } = staticBreadcrumbs;

      if (items.length) {
        staticBreadcrumbs.items =
          scope === REPOSITORY
            ? [...items, { text: __('Repository'), href: router.resolve(to.fullPath).href }]
            : items.slice(0, -1);
      }

      setActiveNavItem(NAV_ITEM_IDS[scope]);
    }

    currentScope = scope;
  };
};
