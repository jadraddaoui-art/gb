<script>
import {
  GlButton,
  GlDisclosureDropdown,
  GlLink,
  GlSprintf,
  GlToggle,
  GlToastMixin,
} from '@gitlab/ui';
import { __, s__ } from '~/locale';
import { createAlert } from '~/alert';
import { parseErrorMessage } from '~/lib/utils/error_message';
import { getIdFromGraphQLId } from '~/graphql_shared/utils';
import glAbilitiesMixin from '~/vue_shared/mixins/gl_abilities_mixin';
import glFeatureFlagsMixin from '~/vue_shared/mixins/gl_feature_flags_mixin';
import ConfirmActionModal from '~/vue_shared/components/confirm_action_modal.vue';
import FlowTriggerEventTokens from 'ee/ai/duo_agents_platform/components/common/flow_trigger_event_tokens.vue';
import updateAiFlowTrigger from 'ee/ai/duo_agents_platform/graphql/mutations/update_ai_flow_trigger.mutation.graphql';
import deleteAiFlowTrigger from 'ee/ai/duo_agents_platform/graphql/mutations/delete_ai_flow_trigger.mutation.graphql';
import aiCatalogFlowQuery from 'ee/ai/catalog/graphql/queries/ai_catalog_flow.query.graphql';
import AutomationModal from 'ee/ai/duo_agents_platform/pages/flow_triggers/components/automation_modal.vue';
import {
  FLOW_TRIGGERS_NEW_ROUTE,
  FLOW_TRIGGERS_EDIT_ROUTE,
  FLOW_TRIGGERS_GROUP_EDIT_ROUTE,
} from 'ee/ai/duo_agents_platform/router/constants';
import {
  canCreateAiFlowTriggers,
  canDeleteAiFlowTriggers,
  canUpdateAiFlowTriggers,
} from '../permissions';
import { getRegistryItem } from '../item_type_registry';
import AiCatalogItemField from './ai_catalog_item_field.vue';

export default {
  name: 'TriggerFieldEE',
  components: {
    GlButton,
    GlDisclosureDropdown,
    GlLink,
    GlSprintf,
    GlToggle,
    AutomationModal,
    ConfirmActionModal,
    AiCatalogItemField,
    FlowTriggerEventTokens,
  },
  mixins: [glAbilitiesMixin(), glFeatureFlagsMixin(), GlToastMixin],
  inject: {
    isGroupNamespace: { default: false },
  },
  props: {
    item: {
      type: Object,
      required: true,
    },
  },
  data() {
    return {
      togglingIds: [],
      triggerIdToDelete: null,
      triggerToEdit: null,
      isAddingTrigger: false,
    };
  },
  computed: {
    itemRegistry() {
      return getRegistryItem(this.item.itemType);
    },
    flowTriggers() {
      const configuration = this.isGroupNamespace
        ? this.item.configurationForGroup
        : this.item.configurationForProject;

      return configuration?.flowTriggers ?? [];
    },
    itemTypeLabel() {
      return this.itemRegistry.label;
    },
    canCreateTriggers() {
      return canCreateAiFlowTriggers({ glAbilities: this.glAbilities });
    },
    canUpdateTriggers() {
      return canUpdateAiFlowTriggers({ glAbilities: this.glAbilities });
    },
    canDeleteTriggers() {
      return canDeleteAiFlowTriggers({ glAbilities: this.glAbilities });
    },
    // Group triggers can only be edited: the create mutation needs a project path.
    canAddInModal() {
      return this.glFeatures.duoAutomations && !this.isGroupNamespace;
    },
    catalogItem() {
      const configuration = this.isGroupNamespace
        ? this.item.configurationForGroup
        : this.item.configurationForProject;
      if (!configuration) return null;

      return {
        id: configuration.id,
        item: {
          id: this.item.id,
          name: this.item.name,
          itemType: this.item.itemType,
          acceptsTriggerGoal: this.item.acceptsTriggerGoal,
          foundationalFlowReference: this.item.foundationalFlowReference,
        },
        parentItemConsumer: null,
      };
    },
  },
  methods: {
    triggerEditPath(triggerId) {
      if (this.isGroupNamespace) {
        return {
          name: FLOW_TRIGGERS_GROUP_EDIT_ROUTE,
          params: {
            id: getIdFromGraphQLId(this.item.id),
            triggerId: getIdFromGraphQLId(triggerId),
          },
        };
      }

      return {
        name: FLOW_TRIGGERS_EDIT_ROUTE,
        params: { id: getIdFromGraphQLId(triggerId) },
      };
    },
    dropdownItems(flowTrigger) {
      const editItem = this.glFeatures.duoAutomations
        ? {
            text: __('Edit'),
            action: () => {
              this.triggerToEdit = flowTrigger;
            },
          }
        : {
            text: __('Edit'),
            to: this.triggerEditPath(flowTrigger.id),
          };
      const deleteItem = {
        text: __('Delete'),
        extraAttrs: { class: '!gl-text-danger' },
        action: () => {
          this.triggerIdToDelete = flowTrigger.id;
        },
      };

      return [
        ...(this.canUpdateTriggers ? [editItem] : []),
        ...(this.canDeleteTriggers ? [deleteItem] : []),
      ];
    },
    isToggling(id) {
      return this.togglingIds.includes(id);
    },
    async toggleTrigger(id, active) {
      this.togglingIds = [...this.togglingIds, id];

      try {
        const { data } = await this.$apollo.mutate({
          mutation: updateAiFlowTrigger,
          variables: { input: { id, active } },
        });

        const { errors } = data.aiFlowTriggerUpdate;

        if (errors.length > 0) {
          createAlert({ message: errors.join(' ') });
          return;
        }

        this.$toast.show(
          active
            ? s__('DuoAgentsPlatform|Automation turned on')
            : s__('DuoAgentsPlatform|Automation turned off'),
        );
      } catch (error) {
        createAlert({
          message: parseErrorMessage(error, s__('DuoAgentsPlatform|Failed to update automation.')),
          error,
          captureError: true,
        });
      } finally {
        this.togglingIds = this.togglingIds.filter((togglingId) => togglingId !== id);
      }
    },
    // The update mutation does not return the name or target, so the cached trigger is stale.
    onTriggerSaved() {
      this.$apollo.getClient().refetchQueries({ include: [this.itemRegistry.queries.item] });
    },
    async deleteTrigger() {
      try {
        const { data } = await this.$apollo.mutate({
          mutation: deleteAiFlowTrigger,
          variables: { id: this.triggerIdToDelete },
          refetchQueries: [aiCatalogFlowQuery],
          awaitRefetchQueries: true,
        });

        const { errors } = data.aiFlowTriggerDelete;

        if (errors.length > 0) {
          createAlert({ message: errors.join(' ') });
          return;
        }

        this.$toast.show(s__('DuoAgentsPlatform|Automation deleted successfully.'));
      } catch (error) {
        createAlert({
          message: parseErrorMessage(error, s__('DuoAgentsPlatform|Failed to delete automation.')),
          error,
          captureError: true,
        });
      } finally {
        this.triggerIdToDelete = null;
      }
    },
  },
  FLOW_TRIGGERS_NEW_ROUTE,
};
</script>

<template>
  <ai-catalog-item-field :title="s__('DuoAgentsPlatform|Automations')">
    <div class="gl-mt-3 gl-flex gl-flex-col gl-gap-3">
      <div
        v-for="flowTrigger in flowTriggers"
        :key="flowTrigger.id"
        class="gl-border gl-flex gl-items-center gl-justify-between gl-rounded-lg gl-p-3"
      >
        <flow-trigger-event-tokens :flow-trigger="flowTrigger" />
        <div
          v-if="flowTrigger.id && !item.foundational && (canUpdateTriggers || canDeleteTriggers)"
          class="gl-flex gl-items-center gl-gap-3 gl-whitespace-nowrap"
        >
          <gl-toggle
            :value="flowTrigger.active"
            :is-loading="isToggling(flowTrigger.id)"
            :disabled="!canUpdateTriggers"
            :label="s__('DuoAgentsPlatform|Automation active')"
            label-position="hidden"
            data-testid="flow-trigger-active-toggle"
            @change="(active) => toggleTrigger(flowTrigger.id, active)"
          />
          <gl-disclosure-dropdown
            :items="dropdownItems(flowTrigger)"
            :toggle-text="__('More actions')"
            text-sr-only
            icon="ellipsis_v"
            category="tertiary"
            no-caret
            placement="bottom-end"
            data-testid="flow-trigger-actions-dropdown"
          />
        </div>
      </div>
      <div v-if="!flowTriggers.length" class="gl-text-subtle">
        <gl-sprintf
          v-if="canCreateTriggers"
          :message="
            s__(
              'AICatalog|No automations configured. %{linkStart}Add an automation%{linkEnd} to make this %{itemType} available.',
            )
          "
        >
          <template #link="{ content }">
            <gl-button v-if="canAddInModal" variant="link" @click="isAddingTrigger = true">{{
              content
            }}</gl-button>
            <gl-link v-else :to="{ name: $options.FLOW_TRIGGERS_NEW_ROUTE }">{{ content }}</gl-link>
          </template>
          <template #itemType>{{ itemTypeLabel }}</template>
        </gl-sprintf>
        <template v-else>
          {{ s__('AICatalog|No automations configured.') }}
        </template>
      </div>
    </div>
    <automation-modal
      v-if="triggerToEdit || isAddingTrigger"
      :automation="triggerToEdit"
      :catalog-item="catalogItem"
      @saved="onTriggerSaved"
      @hidden="
        triggerToEdit = null;
        isAddingTrigger = false;
      "
    />
    <confirm-action-modal
      v-if="triggerIdToDelete"
      modal-id="delete-flow-trigger-modal"
      variant="danger"
      :title="s__('DuoAgentsPlatform|Delete automation')"
      :action-fn="deleteTrigger"
      :action-text="__('Delete')"
      @close="triggerIdToDelete = null"
    >
      {{
        s__(
          'DuoAgentsPlatform|Are you sure you want to delete this automation? This action cannot be undone.',
        )
      }}
    </confirm-action-modal>
  </ai-catalog-item-field>
</template>
