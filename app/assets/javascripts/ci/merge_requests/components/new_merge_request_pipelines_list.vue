<script>
import { GlKeysetPagination, GlLoadingIcon } from '@gitlab/ui';
import { createAlert } from '~/alert';
import { s__ } from '~/locale';
import * as Sentry from '~/sentry/sentry_browser_wrapper';

import { PIPELINE_ALIVE_STATUSES, PIPELINE_ID_KEY } from '~/ci/constants';
import PipelinesEmptyState from '~/ci/common/empty_state/pipelines_empty_state.vue';
import PipelinesErrorState from '~/ci/common/empty_state/pipelines_error_state.vue';
import PipelinesTable from '~/ci/common/pipelines_table.vue';
import retryPipelineMutation from '~/ci/pipeline_details/graphql/mutations/retry_pipeline.mutation.graphql';
import cancelPipelineMutation from '~/ci/pipeline_details/graphql/mutations/cancel_pipeline.mutation.graphql';
import { PIPELINES_PER_PAGE } from '~/ci/pipelines_page/constants';
import { createSubscriptionsCollection } from '~/ci/utils';

import getNewMergeRequestPipelines from '../graphql/queries/get_new_merge_request_pipelines.query.graphql';
import downstreamPipelineStatusUpdatedSubscription from '../graphql/subscriptions/downstream_pipeline_status_updated.subscription.graphql';
import mrPipelineStatusesUpdatedSubscription from '../graphql/subscriptions/mr_pipeline_statuses_updated.subscription.graphql';
import newMergeRequestPipelineStatusesUpdatedSubscription from '../graphql/subscriptions/new_merge_request_pipeline_statuses_updated.subscription.graphql';

const MAX_DOWNSTREAM_SUBSCRIPTIONS = 3;

// `Enums::Ci::Pipeline.ci_branch_sources`. Child pipelines (`parent_pipeline`) share the
// branch and SHA, but the list leaves them out.
const BRANCH_SOURCES = [
  'push',
  'web',
  'trigger',
  'schedule',
  'api',
  'external',
  'pipeline',
  'chat',
  'external_pull_request_event',
];

const isAlive = (pipeline) => PIPELINE_ALIVE_STATUSES.includes(pipeline.detailedStatus?.name);

export default {
  name: 'NewMergeRequestPipelinesList',
  components: {
    GlKeysetPagination,
    GlLoadingIcon,
    PipelinesTable,
    PipelinesEmptyState,
    PipelinesErrorState,
  },
  props: {
    sourceProjectFullPath: {
      type: String,
      required: true,
    },
    targetProjectFullPath: {
      type: String,
      required: false,
      default: '',
    },
    sourceBranch: {
      type: String,
      required: true,
    },
    targetBranch: {
      type: String,
      required: false,
      default: '',
    },
    // Head commit of the source branch: new pipelines on it are added to the list.
    sourceSha: {
      type: String,
      required: false,
      default: '',
    },
    // Same limit as the server-rendered badge, which shows `<limit>+` above it.
    pipelinesCountLimit: {
      type: Number,
      required: false,
      default: null,
    },
  },
  data() {
    return {
      pipelines: {
        count: 0,
        nodes: [],
        pageInfo: {},
      },
      pipelinesError: false,
      pagination: {
        first: PIPELINES_PER_PAGE,
        last: null,
        before: null,
        after: null,
      },
    };
  },
  apollo: {
    pipelines: {
      query: getNewMergeRequestPipelines,
      context: {
        featureCategory: 'continuous_integration',
      },
      variables() {
        return {
          fullPath: this.sourceProjectFullPath,
          sourceBranch: this.sourceBranch,
          targetBranch: this.targetBranch || null,
          targetProjectPath: this.targetProjectFullPath || null,
          countLimit: this.pipelinesCountLimit,
          ...this.pagination,
        };
      },
      update(data) {
        this.pipelinesError = false;
        const pipelines = data?.project?.newMergeRequestPipelines;

        return {
          count: pipelines?.count || 0,
          nodes: pipelines?.nodes || [],
          pageInfo: pipelines?.pageInfo || {},
        };
      },
      error(err) {
        this.pipelinesError = true;
        Sentry.captureException(err);
      },
    },
    $subscribe: {
      // eslint-disable-next-line @gitlab/vue-no-undef-apollo-properties -- `result` handles the payload, nothing is stored in data
      headCommitPipeline: {
        query: newMergeRequestPipelineStatusesUpdatedSubscription,
        variables() {
          return { projectFullPath: this.sourceProjectFullPath, sha: this.sourceSha };
        },
        skip() {
          return !this.sourceSha;
        },
        result({ data }) {
          // Rows already shown update from the normalized cache. A new pipeline that the
          // list includes needs the list again, which then shows it.
          const pipeline = data?.ciPipelineStatusesUpdated;
          if (
            pipeline &&
            this.isFirstPage &&
            this.belongsToList(pipeline) &&
            !this.pipelines.nodes.some(({ id }) => id === pipeline.id)
          ) {
            this.loadNewestPipelines();
          }
        },
        error(err) {
          Sentry.captureException(err);
        },
      },
    },
  },
  computed: {
    // The list is newest first, so a new pipeline can only appear on the first page.
    isFirstPage() {
      return !this.pipelines.pageInfo.hasPreviousPage;
    },
    isLoading() {
      return this.$apollo.queries.pipelines.loading && !this.pipelines.nodes.length;
    },
    hasPipelines() {
      return this.pipelines.nodes.length > 0;
    },
    aliveParentIds() {
      return this.pipelines.nodes.filter((pipeline) => isAlive(pipeline)).map(({ id }) => id);
    },
    aliveDownstreamIds() {
      return this.pipelines.nodes.flatMap((pipeline) =>
        (pipeline.downstream?.nodes || [])
          .slice(0, MAX_DOWNSTREAM_SUBSCRIPTIONS)
          .filter((downstream) => isAlive(downstream))
          .map(({ id }) => id),
      );
    },
    showPagination() {
      const { hasNextPage, hasPreviousPage } = this.pipelines.pageInfo;
      return hasNextPage || hasPreviousPage;
    },
  },
  watch: {
    aliveParentIds(ids) {
      this.parentSubscriptions.syncSubscriptions(ids, (pipelineId) =>
        this.subscribeToPipeline(mrPipelineStatusesUpdatedSubscription, pipelineId),
      );
    },
    aliveDownstreamIds(ids) {
      this.downstreamSubscriptions.syncSubscriptions(ids, (pipelineId) =>
        this.subscribeToPipeline(downstreamPipelineStatusUpdatedSubscription, pipelineId),
      );
    },
    'pipelines.count': {
      handler(count) {
        // `count(limit:)` returns limit + 1 when there are more pipelines than the limit.
        const limit = this.pipelinesCountLimit;
        const pipelineCount = limit && count > limit ? `${limit}+` : count;

        this.$el?.dispatchEvent(
          new CustomEvent('update-pipelines-count', { detail: { pipelineCount }, bubbles: true }),
        );
      },
    },
  },
  created() {
    this.parentSubscriptions = createSubscriptionsCollection();
    this.downstreamSubscriptions = createSubscriptionsCollection();
  },
  beforeDestroy() {
    this.parentSubscriptions.unsubscribeAll();
    this.downstreamSubscriptions.unsubscribeAll();
  },
  methods: {
    // Mirrors `triggered_for_branch` in Ci::PipelinesForMergeRequestFinder.
    belongsToList({ type, ref, source }) {
      return type === 'branch' && ref === this.sourceBranch && BRANCH_SOURCES.includes(source);
    },
    async action({ pipeline, mutation, mutationType, defaultErrorMessage }) {
      try {
        const { data } = await this.$apollo.mutate({
          mutation,
          variables: { id: pipeline.id },
        });

        const [errorMessage] = data[mutationType]?.errors ?? [];

        if (errorMessage) {
          throw new Error(errorMessage);
        }

        this.refetchPipelines();
      } catch (error) {
        createAlert({ message: defaultErrorMessage, captureError: true, error });
      }
    },
    retryPipeline(pipeline) {
      this.action({
        pipeline,
        mutation: retryPipelineMutation,
        mutationType: 'pipelineRetry',
        defaultErrorMessage: s__('Pipelines|The pipeline could not be retried.'),
      });
    },
    cancelPipeline(pipeline) {
      this.action({
        pipeline,
        mutation: cancelPipelineMutation,
        mutationType: 'pipelineCancel',
        defaultErrorMessage: s__('Pipelines|The pipeline could not be canceled.'),
      });
    },
    // The payload normalizes into the cached pipeline by id, so the row updates by itself.
    subscribeToPipeline(document, pipelineId) {
      const { unsubscribe } = this.$apollo.queries.pipelines.subscribeToMore({
        document,
        variables: { pipelineId },
        updateQuery: (previousData) => previousData,
        onError: (error) => Sentry.captureException(error),
      });
      return unsubscribe;
    },
    refetchPipelines() {
      this.$apollo.queries.pipelines.refetch();
    },
    async loadNewestPipelines() {
      // The first page reached with Previous is `last: N` before a cursor. That window
      // keeps the older rows, so it would drop the new pipeline at the top.
      if (this.pagination.before) {
        this.pagination = { first: PIPELINES_PER_PAGE, last: null, before: null, after: null };
        // Let the query take the new variables. The cache can still hold an older first page.
        await this.$nextTick();
      }
      this.refetchPipelines();
    },
    nextPage() {
      this.pagination = {
        first: PIPELINES_PER_PAGE,
        last: null,
        before: null,
        after: this.pipelines.pageInfo.endCursor,
      };
    },
    prevPage() {
      this.pagination = {
        first: null,
        last: PIPELINES_PER_PAGE,
        before: this.pipelines.pageInfo.startCursor,
        after: null,
      };
    },
  },
  pipelineIdKey: PIPELINE_ID_KEY,
};
</script>
<template>
  <div>
    <gl-loading-icon
      v-if="isLoading"
      :label="s__('Pipelines|Loading pipelines')"
      size="lg"
      class="gl-mt-6"
    />

    <pipelines-error-state v-else-if="pipelinesError" />

    <pipelines-empty-state
      v-else-if="!hasPipelines"
      :title="s__('Pipelines|There are currently no pipelines.')"
    />

    <div v-else>
      <pipelines-table
        :pipelines="pipelines.nodes"
        :pipeline-id-type="$options.pipelineIdKey"
        class="@lg/panel:-gl-mt-px"
        @cancel-pipeline="cancelPipeline"
        @job-action-executed="refetchPipelines"
        @retry-pipeline="retryPipeline"
      />
      <div class="gl-mt-5 gl-flex gl-justify-center">
        <gl-keyset-pagination
          v-if="showPagination"
          v-bind="pipelines.pageInfo"
          @prev="prevPage"
          @next="nextPage"
        />
      </div>
    </div>
  </div>
</template>
