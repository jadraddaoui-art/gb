import { join } from 'node:path';
import { loadFixturesMap } from 'ee_jest/integration/core/fixture_utils';
import restMergeRequestDiscussionsVariants from './fixture_variants/rest_merge_request_discussions';

const FIXTURES_PATH = join('tmp/tests/frontend/fixtures-ee/merge_request_notes/integration/');

export const {
  discussions,
  discussionsRootDataset,
  discussionsRootDatasetClosed,
  discussionDiffLines,
} = loadFixturesMap(FIXTURES_PATH);

export const DIFFS_METADATA_PATH = /\/-\/merge_requests\/\d+\/diffs_metadata\.json/;

export const mergeRequestNotesRestEndpoints = [
  {
    name: 'mergeRequestDiscussions',
    method: 'get',
    path: /\/-\/merge_requests\/\d+\/discussions\.json/,
    variants: restMergeRequestDiscussionsVariants,
  },
  {
    name: 'mergeRequestDiscussionDiffLines',
    method: 'get',
    path: /\/-\/merge_requests\/\d+\/discussions\/[0-9a-f]{40}$/,
    response: discussionDiffLines,
  },
];
