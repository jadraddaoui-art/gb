import { setHTMLFixture, resetHTMLFixture } from 'helpers/fixtures';
import initCommitSessionRows from 'ee/commit/init_commit_session_rows';
import commitSessionsBySha from 'ee/commit/commit_sessions_by_sha';
import { captureException } from '~/sentry/sentry_browser_wrapper';

jest.mock('ee/commit/commit_sessions_by_sha');
jest.mock('~/sentry/sentry_browser_wrapper');

const sessions = {
  count: 2,
  nodes: [
    { id: 'gid://gitlab/Ai::DuoWorkflows::Workflow/1', webPath: '/sessions/1' },
    { id: 'gid://gitlab/Ai::DuoWorkflows::Workflow/2', webPath: '/sessions/2' },
  ],
};

const row = (sha) => `<li><span class="js-commit-session-row" data-sha="${sha}"></span></li>`;

describe('initCommitSessionRows', () => {
  const findRows = () => document.querySelectorAll('[data-testid="commit-session-row"]');
  const findPlaceholders = () => document.querySelectorAll('.js-commit-session-row');

  beforeEach(() => {
    commitSessionsBySha.mockReturnValue({ abc: sessions });
    setHTMLFixture(`<ul>${row('abc')}${row('def')}</ul>`);
  });

  afterEach(() => {
    resetHTMLFixture();
  });

  it('looks up the sessions of every row at once', () => {
    initCommitSessionRows();

    expect(commitSessionsBySha).toHaveBeenCalledTimes(1);
    expect(commitSessionsBySha).toHaveBeenCalledWith(['abc', 'def']);
  });

  it('mounts a session row only on commits with sessions', () => {
    initCommitSessionRows();

    expect(findRows()).toHaveLength(1);
    expect(findRows()[0].textContent).toContain('2 sessions');
    expect(findRows()[0].getAttribute('href')).toBe('/sessions/1');
    expect(document.querySelector('[data-sha="def"]').childElementCount).toBe(0);
  });

  it('shows no session row when there are no sessions', () => {
    commitSessionsBySha.mockReturnValue({});

    initCommitSessionRows();

    expect(findRows()).toHaveLength(0);
  });

  it('shows no session rows and reports the error when the lookup fails', () => {
    const error = new Error('lookup failed');
    commitSessionsBySha.mockImplementation(() => {
      throw error;
    });

    expect(() => initCommitSessionRows()).not.toThrow();
    expect(findRows()).toHaveLength(0);
    expect(captureException).toHaveBeenCalledWith(error);
  });

  it('only looks up rows added since the last call', () => {
    initCommitSessionRows();
    document.querySelector('ul').insertAdjacentHTML('beforeend', row('ghi'));

    initCommitSessionRows();

    expect(commitSessionsBySha).toHaveBeenLastCalledWith(['ghi']);
    expect(findPlaceholders()).toHaveLength(0);
    expect(findRows()).toHaveLength(1);
  });

  it('only handles rows inside the given container', () => {
    setHTMLFixture(`<ul id="mounted">${row('abc')}</ul><ul>${row('def')}</ul>`);

    initCommitSessionRows(document.querySelector('#mounted'));

    expect(commitSessionsBySha).toHaveBeenCalledWith(['abc']);
    expect(findPlaceholders()).toHaveLength(1);
  });

  it('does nothing without placeholders', () => {
    resetHTMLFixture();

    initCommitSessionRows();

    expect(commitSessionsBySha).not.toHaveBeenCalled();
  });
});
