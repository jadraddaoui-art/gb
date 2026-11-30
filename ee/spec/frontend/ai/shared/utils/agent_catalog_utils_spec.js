import * as Sentry from '~/sentry/sentry_browser_wrapper';
import getConfiguredAgents from 'ee/ai/graphql/get_configured_agents.query.graphql';
import getFoundationalChatAgents from 'ee/ai/graphql/get_foundational_chat_agents.graphql';
import {
  catalogAgentsFromResponse,
  getCatalogAgentsQuery,
  getFoundationalAgentsQuery,
  fetchMoreConfiguredAgents,
  CONFIGURED_AGENTS_PER_PAGE,
} from 'ee/ai/shared/utils/agent_catalog_utils';
import {
  MOCK_PROJECT_ID,
  MOCK_NAMESPACE_ID,
  MOCK_FOUNDATIONAL_CHAT_AGENTS_RESPONSE,
} from 'ee_jest/ai/duo_agentic_chat/utils/mock_data';

jest.mock('~/sentry/sentry_browser_wrapper');

describe('agent_catalog_utils', () => {
  describe('getCatalogAgentsQuery', () => {
    it.each`
      description      | queryVariables
      ${'projectId'}   | ${{ projectId: MOCK_PROJECT_ID }}
      ${'namespaceId'} | ${{ namespaceId: MOCK_NAMESPACE_ID }}
    `('returns correct query config with $description', ({ queryVariables }) => {
      const queryObject = getCatalogAgentsQuery(queryVariables);

      expect(queryObject.query).toBe(getConfiguredAgents);
      expect(queryObject.variables).toEqual({
        ...queryVariables,
        first: CONFIGURED_AGENTS_PER_PAGE,
      });
    });
  });

  describe('fetchMoreConfiguredAgents', () => {
    it('does not fetch more when hasNextPage is false', () => {
      const mockQuery = { fetchMore: jest.fn() };
      const pageInfo = { hasNextPage: false, endCursor: 'cursor' };

      fetchMoreConfiguredAgents(mockQuery, pageInfo);

      expect(mockQuery.fetchMore).not.toHaveBeenCalled();
    });

    it('does not fetch more when pageInfo is null', () => {
      const mockQuery = { fetchMore: jest.fn() };

      fetchMoreConfiguredAgents(mockQuery, null);

      expect(mockQuery.fetchMore).not.toHaveBeenCalled();
    });

    it('calls fetchMore with correct variables when hasNextPage is true', () => {
      const mockQuery = { fetchMore: jest.fn().mockResolvedValue({}) };
      const pageInfo = { hasNextPage: true, endCursor: 'cursor123' };

      fetchMoreConfiguredAgents(mockQuery, pageInfo);

      expect(mockQuery.fetchMore).toHaveBeenCalledWith({
        variables: {
          first: CONFIGURED_AGENTS_PER_PAGE,
          after: 'cursor123',
        },
        updateQuery: expect.any(Function),
      });
    });

    it('merges previous and new nodes in updateQuery', () => {
      const mockQuery = { fetchMore: jest.fn().mockResolvedValue({}) };
      const pageInfo = { hasNextPage: true, endCursor: 'cursor' };

      fetchMoreConfiguredAgents(mockQuery, pageInfo);

      const { updateQuery } = mockQuery.fetchMore.mock.calls[0][0];

      const previousResult = {
        aiCatalogConfiguredItems: {
          nodes: [{ id: 'node1' }],
          pageInfo: { hasNextPage: true, endCursor: 'cursor1' },
        },
      };

      const fetchMoreResult = {
        aiCatalogConfiguredItems: {
          nodes: [{ id: 'node2' }],
          pageInfo: { hasNextPage: false, endCursor: 'cursor2' },
        },
      };

      const merged = updateQuery(previousResult, { fetchMoreResult });

      expect(merged.aiCatalogConfiguredItems.nodes).toEqual([{ id: 'node1' }, { id: 'node2' }]);
      expect(merged.aiCatalogConfiguredItems.pageInfo).toEqual({
        hasNextPage: false,
        endCursor: 'cursor2',
      });
    });
  });

  describe('getFoundationalAgentsQuery', () => {
    const queryVariables = {
      projectId: MOCK_PROJECT_ID,
      namespaceId: MOCK_NAMESPACE_ID,
    };

    it('returns correct query config with projectId and namespaceId', () => {
      const queryObject = getFoundationalAgentsQuery(queryVariables);

      expect(queryObject.query).toBe(getFoundationalChatAgents);
      expect(queryObject.variables).toBe(queryVariables);
    });

    it('correctly returns agents and adds foundational flag', () => {
      const queryObject = getFoundationalAgentsQuery(queryVariables);
      const result = queryObject.update(MOCK_FOUNDATIONAL_CHAT_AGENTS_RESPONSE.data);
      expect(result).toEqual([
        {
          id: 'gid://gitlab/Ai::FoundationalChatAgent/chat',
          name: 'GitLab Duo Agent',
          description: 'Duo is your general development assistant',
          referenceWithVersion: 'chat',
          flowConfig: {
            flowConfigId: 'chat',
            flowConfigSchemaVersion: null,
            flowVersion: '^1.0.0',
          },
          foundational: true,
        },
        {
          id: 'gid://gitlab/Ai::FoundationalChatAgent/agent-v1',
          name: 'Cool agent',
          description: 'An agent that makes things cooler',
          referenceWithVersion: 'agent/v1',
          flowConfig: null,
          foundational: true,
        },
      ]);
    });
  });

  describe('catalogAgentsFromResponse', () => {
    const validNode = {
      id: 'consumer-1',
      pinnedVersionPrefix: '1.0.0',
      pinnedItemVersion: { id: 'version-1' },
      item: { id: 'agent-1', name: 'Agent One', description: 'Works fine' },
    };

    const nullPinnedNode = {
      id: 'consumer-2',
      pinnedVersionPrefix: '1.2.3',
      pinnedItemVersion: null,
      item: { id: 'agent-2', name: 'Broken Agent', description: 'Missing version' },
    };

    describe('when all nodes have pinnedItemVersion', () => {
      it('maps nodes to agents with pinnedItemVersionId', () => {
        const data = { aiCatalogConfiguredItems: { nodes: [validNode] } };

        expect(catalogAgentsFromResponse(data)).toEqual([
          {
            ...validNode.item,
            pinnedItemVersionId: 'version-1',
            pinnedItemVersion: validNode.pinnedItemVersion,
          },
        ]);
      });

      it('does not call Sentry', () => {
        const data = { aiCatalogConfiguredItems: { nodes: [validNode] } };
        catalogAgentsFromResponse(data);

        expect(Sentry.captureMessage).not.toHaveBeenCalled();
      });
    });

    describe('when a node has null pinnedItemVersion', () => {
      it('filters out the node with null pinnedItemVersion', () => {
        const data = { aiCatalogConfiguredItems: { nodes: [validNode, nullPinnedNode] } };

        expect(catalogAgentsFromResponse(data)).toEqual([
          {
            ...validNode.item,
            pinnedItemVersionId: 'version-1',
            pinnedItemVersion: validNode.pinnedItemVersion,
          },
        ]);
      });

      it('reports to Sentry with consumerId, itemId, pinnedVersionPrefix and totalNodes', () => {
        const data = { aiCatalogConfiguredItems: { nodes: [validNode, nullPinnedNode] } };
        catalogAgentsFromResponse(data);

        expect(Sentry.captureMessage).toHaveBeenCalledWith(
          'getConfiguredAgents: nodes with null pinnedItemVersion',
          {
            level: 'warning',
            extra: {
              affectedConsumers: [
                {
                  consumerId: nullPinnedNode.id,
                  itemId: nullPinnedNode.item.id,
                  pinnedVersionPrefix: nullPinnedNode.pinnedVersionPrefix,
                },
              ],
              totalNodes: 2,
            },
            fingerprint: ['workflow-catalog', 'pinned-version-null'],
          },
        );
      });
    });
  });
});
