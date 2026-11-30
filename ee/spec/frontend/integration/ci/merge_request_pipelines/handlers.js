import { join } from 'node:path';
import { HttpResponse } from 'msw';
import {
  loadFixturesMap,
  mapStaticOperationHandlers,
} from 'ee_jest/integration/core/fixture_utils';
import './fixture_variants/get_merge_request_pipelines';

const FIXTURES_PATH = join(
  'tmp/tests/frontend/fixtures-ee/graphql/ci/merge_request_pipelines/integration/',
);

const OPERATION_HANDLERS = mapStaticOperationHandlers(loadFixturesMap(FIXTURES_PATH));

export function handleMergeRequestPipelinesOperation({ operationName }) {
  const handler = OPERATION_HANDLERS[operationName];

  return handler ? HttpResponse.json(handler()) : null;
}
