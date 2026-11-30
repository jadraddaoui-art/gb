import { http, HttpResponse } from 'msw';
import { pinia } from '~/pinia/instance';
import { apolloProvider } from '~/graphql_shared/issuable_client';
import { setupNotesState } from '~/mr_notes/init_mr_notes';
import { useMrNotes } from '~/mr_notes/store/legacy_mr_notes';
import NotesApp from '~/notes/components/notes_app.vue';
import { useNotes } from '~/notes/store/legacy_notes';
import { useDiscussions } from '~/notes/store/discussions';
import { getNotesFilterData } from '~/notes/utils/get_notes_filter_data';
import { server } from 'ee_jest/integration/server';
import { fullMount, screen, within } from 'ee_jest/integration/helpers/test_helpers';
import { DIFFS_METADATA_PATH, discussions, discussionsRootDataset } from './rest_endpoints';

const notes = discussions.flatMap((discussion) => discussion.notes);

export const diffNote = notes.find((note) => note.type === 'DiffNote');
export const normalNote = notes.find((note) => note.type !== 'DiffNote');

// Mirrors app/assets/javascripts/mr_notes/init_notes.js, fed the dataset the MR page renders.
export async function mountMergeRequestNotesApp({
  dataset = discussionsRootDataset,
  fetchMetadata = false,
} = {}) {
  const notesStore = useNotes(pinia);
  const mrNotesStore = useMrNotes(pinia);

  // The notes store keeps its discussions in a separate store, which its reset leaves alone.
  notesStore.$reset();
  useDiscussions(pinia).$reset();
  mrNotesStore.$reset();
  setupNotesState(dataset);

  const wrapper = fullMount(NotesApp, {
    pinia,
    apolloProvider,
    provide: { reportAbusePath: dataset.reportAbusePath, mrFilter: true },
    propsData: {
      noteableData: notesStore.noteableData,
      notesData: notesStore.notesData,
      shouldShow: true,
      ...getNotesFilterData({ dataset }),
    },
  });

  // The page always fetches the merge request metadata. Tests that need it opt in.
  if (fetchMetadata) {
    await mrNotesStore.fetchMrMetadata();
  }

  await notesStore.fetchNotes();

  return wrapper;
}

export const useFailingDiffsMetadata = () => {
  server.use(http.get(DIFFS_METADATA_PATH, () => new HttpResponse(null, { status: 500 })));
};

export const findNote = (note) => document.getElementById(`note_${note.id}`);

export const findInNote = (note) => within(findNote(note));

export const findDiscussion = (discussion) =>
  screen
    .queryAllByTestId('discussion-content')
    .find((el) => el.dataset.discussionId === discussion.id) ?? null;

export const findCommentField = () => screen.queryByTestId('comment-field');

export const findCommentTypeDropdown = () => screen.queryByTestId('comment-button');

export const findSubmitButton = () =>
  findCommentTypeDropdown()?.querySelector('button[type="submit"]') ?? null;

export const findCommentTypeToggle = () => {
  const dropdown = findCommentTypeDropdown();

  return dropdown ? within(dropdown).queryByTestId('base-dropdown-toggle') : null;
};

export const findCommentTypeItem = (value) => screen.queryByTestId(`listbox-item-${value}`);

export const findCloseReopenButton = () => screen.queryByTestId('close-reopen-button');
