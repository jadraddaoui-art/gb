import {
  getText,
  waitForAssertion,
  waitForElement,
} from 'ee_jest/integration/helpers/test_helpers';
import { findIssueToEdit, selectIssue } from 'ee_jest/integration/work_items/test_helpers';
import {
  setupWorkItemsListApollo,
  createWorkItemsListRouter,
  setupWorkItemsDrawerHooks,
  mountWorkItemsListApp,
} from '../drawer_shared_test_helpers';

setupWorkItemsListApollo();

// The wiki pages come from the autocomplete_sources endpoint in rich_text_editor/rest_endpoints.js.
describe('Work item comment autocomplete', () => {
  const router = createWorkItemsListRouter();

  setupWorkItemsDrawerHooks();

  const findTextarea = () =>
    document.getElementById('contextual-panel-portal')?.querySelector('textarea') ?? null;
  // at.js keeps one hidden view per trigger, so look up the wiki one by id.
  const findMenu = () => document.querySelector('#at-view-wikis ul');

  setupBeforeEach(async () => {
    mountWorkItemsListApp({ router });
    await waitForElement(findIssueToEdit);
    await selectIssue();
    await waitForElement(findTextarea);
  });

  describe('when a wiki link is started in a reply', () => {
    // at.js reads the caret to find the trigger, so the selection has to be set before the
    // input event it listens to.
    beforeEach(() => {
      const textarea = findTextarea();
      textarea.focus();
      textarea.value = '[[My';
      textarea.setSelectionRange(4, 4);
      textarea.dispatchEvent(new Event('input', { bubbles: true }));
      textarea.dispatchEvent(new KeyboardEvent('keyup', { bubbles: true }));
    });

    it('offers matching wiki pages and inserts the picked one', async () => {
      await waitForAssertion(() => {
        expect(getText(findMenu())).toContain('My Cool Wiki Page (My-Cool-Wiki-Page)');
      });

      findTextarea().dispatchEvent(
        new KeyboardEvent('keydown', { key: 'Enter', keyCode: 13, bubbles: true }),
      );

      await waitForAssertion(() => {
        expect(findTextarea().value).toContain('[[My Cool Wiki Page|My-Cool-Wiki-Page]]');
      });
    });
  });
});
