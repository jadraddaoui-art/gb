<script>
import { s__ } from '~/locale';
import PageHeading from '~/vue_shared/components/page_heading.vue';
import BlsaWhatsNewSpotlight from 'ee/vue_shared/components/blsa_whats_new_spotlight.vue';

import Dashboard from './inventory_dashboard.vue';

export default {
  name: 'SecurityInventoryApp',
  components: {
    PageHeading,
    Dashboard,
    BlsaWhatsNewSpotlight,
  },
  inject: ['canAdminRootGroup', 'showBlsaSpotlight'],
  i18n: {
    title: s__('SecurityInventory|Security inventory'),
    description: s__(
      'SecurityInventory|View security coverage and vulnerabilities for all the projects in this group.',
    ),
  },
};
</script>

<template>
  <div>
    <page-heading data-testid="vulnerability-report-header">
      <template #heading>
        <div class="gl-flex gl-items-start">
          <span>{{ $options.i18n.title }}</span>
        </div>
      </template>
      <template #description>{{ $options.i18n.description }}</template></page-heading
    >
    <blsa-whats-new-spotlight
      v-if="showBlsaSpotlight"
      :can-act="canAdminRootGroup"
      class="gl-mb-3"
    />
    <dashboard />
  </div>
</template>
