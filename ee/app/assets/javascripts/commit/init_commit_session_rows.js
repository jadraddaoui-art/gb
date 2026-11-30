import Vue from 'vue';
import { captureException } from '~/sentry/sentry_browser_wrapper';
import commitSessionsBySha from './commit_sessions_by_sha';
import CommitSessionRow from './components/commit_session_row.vue';

/**
 * Mounts a session row on each server-rendered commit row in `container` that has sessions.
 * Each placeholder is handled once, so "Load more" only looks up the rows it adds.
 */
export default function initCommitSessionRows(container = document) {
  const els = [...container.querySelectorAll('.js-commit-session-row')];
  if (!els.length) return;

  els.forEach((el) => el.classList.remove('js-commit-session-row'));
  let sessions;
  try {
    sessions = commitSessionsBySha(els.map((el) => el.dataset.sha));
  } catch (error) {
    // Rows stay as they are without sessions; the page around them keeps working.
    captureException(error);
    return;
  }

  els.forEach((el) => {
    const commitSessions = sessions[el.dataset.sha];
    if (!commitSessions?.count) return;

    // eslint-disable-next-line no-new
    new Vue({
      el,
      name: 'CommitSessionRowRoot',
      render: (createElement) =>
        createElement(CommitSessionRow, {
          props: { sessions: commitSessions, separated: true },
        }),
    });
  });
}
