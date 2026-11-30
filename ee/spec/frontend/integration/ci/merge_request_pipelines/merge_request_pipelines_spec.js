import { getIdFromGraphQLId } from '~/graphql_shared/utils';
import { getText, screen, waitForElement, within } from 'ee_jest/integration/helpers/test_helpers';
import pipelinesVariants from './fixture_variants/get_merge_request_pipelines';
import {
  findDownstreamPipelines,
  findEmptyState,
  findInPipelineRow,
  findPipelineRow,
  findRunPipelineButton,
  mountMergeRequestPipelinesTab,
} from './test_setup';

const [pipeline] = pipelinesVariants.BASE.data.project.mergeRequest.pipelines.nodes;

describe('Merge request pipelines tab', () => {
  describe('when the merge request has a branch pipeline', () => {
    setupBeforeEach(async () => {
      mountMergeRequestPipelinesTab();

      await waitForElement(findPipelineRow);
      await waitForElement(findDownstreamPipelines);
    });

    it('shows the pipeline with its status, mini graph and actions', () => {
      expect(getText(findInPipelineRow('ci-icon-text'))).toBe('Passed');
      expect(getText(findInPipelineRow('pipeline-url-link'))).toContain(
        `#${getIdFromGraphQLId(pipeline.id)}`,
      );
      expect(findInPipelineRow('pipeline-mini-graph')).not.toBe(null);
      expect(findInPipelineRow('pipelines-manual-actions-dropdown')).not.toBe(null);
      expect(findInPipelineRow('pipeline-multi-actions-dropdown')).not.toBe(null);
      expect(screen.queryByTestId('failed-jobs-card')).toBe(null);
    });

    it('hides the Run pipeline button', () => {
      expect(findRunPipelineButton()).toBe(null);
    });

    it('shows downstream pipelines and the counter in the mini graph', () => {
      const downstream = findDownstreamPipelines();

      expect(findInPipelineRow('downstream-arrow-icon')).not.toBe(null);
      expect(within(downstream).queryAllByTestId('pipeline-mini-graph-dropdown')).toHaveLength(3);
      expect(getText(within(downstream).queryByTestId('downstream-pipeline-counter'))).toBe('+1');
    });
  });

  describe('when the latest pipeline is a merged results pipeline', () => {
    setupBeforeEach(async () => {
      mountMergeRequestPipelinesTab('MERGED_RESULT');

      await waitForElement(findPipelineRow);
    });

    it('shows the Run pipeline button', () => {
      expect(getText(findRunPipelineButton())).toBe('Run pipeline');
    });
  });

  describe('when the merge request has no pipelines', () => {
    setupBeforeEach(async () => {
      mountMergeRequestPipelinesTab('EMPTY');

      await waitForElement(findEmptyState);
    });

    it('shows the empty state with the Run pipeline button', () => {
      expect(getText(findRunPipelineButton())).toBe('Run pipeline');
    });
  });
});
