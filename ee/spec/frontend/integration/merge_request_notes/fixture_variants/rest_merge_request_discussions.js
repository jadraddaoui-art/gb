import discussions from 'test_fixtures/merge_request_notes/integration/discussions.json';
import discussionsResolved from 'test_fixtures/merge_request_notes/integration/discussions_resolved.json';
import discussionsWithSuggestion from 'test_fixtures/merge_request_notes/integration/discussions_with_suggestion.json';
import { defineRestFixtureVariants } from 'ee_jest/integration/core/fixture_variant_schema';

export default defineRestFixtureVariants({
  query: 'restMergeRequestDiscussions',
  variants: {
    BASE: discussions,
    RESOLVED: discussionsResolved,
    WITH_SUGGESTION: discussionsWithSuggestion,
  },
});
