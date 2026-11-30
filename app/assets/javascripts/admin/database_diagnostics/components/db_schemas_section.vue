<script>
import { GlBadge, GlIcon, GlTableLite } from '@gitlab/ui';
import { s__ } from '~/locale';

export default {
  name: 'DbSchemasSection',
  components: { GlBadge, GlIcon, GlTableLite },
  props: {
    schemas: {
      type: Array,
      required: true,
    },
  },
  fields: [
    { key: 'name', label: s__('DatabaseDiagnostics|Schema') },
    { key: 'owner', label: s__('DatabaseDiagnostics|Owner') },
  ],
};
</script>

<template>
  <section>
    <h4 class="gl-heading-5 gl-flex gl-items-center gl-gap-3">
      <gl-icon name="information-o" variant="info" />
      {{ s__('DatabaseDiagnostics|Schemas') }}
    </h4>

    <gl-table-lite
      :items="schemas"
      :fields="$options.fields"
      stacked="md"
      data-testid="schemas-table"
    >
      <template #cell(name)="{ item }">
        {{ item.name }}
        <gl-badge v-if="item.current" variant="info" class="gl-ml-2">
          {{ s__('DatabaseDiagnostics|Current') }}
        </gl-badge>
      </template>
    </gl-table-lite>
  </section>
</template>
