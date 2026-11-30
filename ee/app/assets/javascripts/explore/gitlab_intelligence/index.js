import { initVueApp } from '~/lib/utils/vue3compat/init_vue_app';
import GitlabIntelligenceApp from './components/app.vue';
import { createRouter } from './router';

export const initGitlabIntelligence = () => {
  const el = document.getElementById('js-explore-gitlab-intelligence');

  if (!el) {
    return false;
  }

  const { basePath } = el.dataset;

  return initVueApp({
    el,
    name: 'GitlabIntelligenceRoot',
    router: createRouter(basePath),
    component: GitlabIntelligenceApp,
  });
};
