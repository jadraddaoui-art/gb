<script>
import { GlEmptyState } from '@gitlab/ui';

export default {
  name: 'TestCaseEmptyState',
  components: {
    GlEmptyState,
  },
};
</script>

<template>
  <gl-empty-state
    :title="__('Improve quality with test cases')"
    :description="
      __('Create testing scenarios by defining project conditions in your development platform.')
    "
    illustration-name="empty-todos-md"
  />
</template>
