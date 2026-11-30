<script>
import MemoryGroupSelector from './memory_group_selector.vue';

export default {
  name: 'UserMemoryApp',
  components: { MemoryGroupSelector },
  props: {
    defaultGroupId: { type: String, required: false, default: null },
    showGroupSelector: { type: Boolean, required: false, default: false },
  },
};
</script>

<template>
  <div data-testid="user-memory-app">
    <memory-group-selector v-if="showGroupSelector" :default-group-id="defaultGroupId" />
  </div>
</template>
