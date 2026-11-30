import Vue from 'vue';
import VueApollo from 'vue-apollo';
import { parseBoolean } from '@gitlab/frontend-utils';
import createDefaultClient from '~/lib/graphql';
import UserMemoryApp from './components/user_memory_app.vue';

Vue.use(VueApollo);

export const initUserMemoryApp = (el = document.getElementById('js-user-memory-app')) => {
  if (!el) return null;

  const { defaultGroupId, showGroupSelector } = el.dataset;

  return new Vue({
    el,
    name: 'UserMemoryRoot',
    apolloProvider: new VueApollo({ defaultClient: createDefaultClient() }),
    render(createElement) {
      return createElement(UserMemoryApp, {
        props: {
          defaultGroupId: defaultGroupId || null,
          showGroupSelector: parseBoolean(showGroupSelector),
        },
      });
    },
  });
};
