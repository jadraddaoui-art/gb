import { setQueryVariant } from 'ee_jest/integration/helpers/setup_utils';
import {
  screen,
  waitAndClick,
  waitForAssertion,
  waitForElement,
  within,
} from 'ee_jest/integration/helpers/test_helpers';
import restMergeRequestDiscussionsVariants from './fixture_variants/rest_merge_request_discussions';
import { findNote, mountMergeRequestNotesApp, useFailingDiffsMetadata } from './test_setup';

const suggestionNote = restMergeRequestDiscussionsVariants.WITH_SUGGESTION.flatMap(
  ({ notes }) => notes,
).find(({ suggestions }) => suggestions?.length);

const findApplySuggestionToggle = () => {
  const note = findNote(suggestionNote);
  const dropdown = note ? within(note).queryByTestId('apply-suggestion-dropdown') : null;

  return dropdown ? within(dropdown).queryByTestId('base-dropdown-toggle') : null;
};

describe('Suggestion on the merge request overview', () => {
  describe('when the merge request metadata fails to load', () => {
    setupBeforeEach(async () => {
      setQueryVariant(restMergeRequestDiscussionsVariants).withSuggestion();
      useFailingDiffsMetadata();
      await mountMergeRequestNotesApp({ fetchMetadata: true });
      await waitForElement(findApplySuggestionToggle);
    });

    describe('when applying the suggestion', () => {
      beforeEach(async () => {
        await waitAndClick(findApplySuggestionToggle);
        // The panel is in the DOM while closed, so wait for it to open first.
        await waitForAssertion(() =>
          expect(findApplySuggestionToggle().getAttribute('aria-expanded')).toBe('true'),
        );
      });

      it('displays an error', () => {
        expect(
          screen.queryByText(
            'Unable to fully load the default commit message. You can still apply this suggestion and the commit message will be correct.',
          ),
        ).not.toBeNull();
      });
    });
  });
});
