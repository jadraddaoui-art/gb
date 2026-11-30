import { buildSession } from 'ee_jest/ai/mocks';
import {
  AGENT_STEP_PILL_VARIANTS,
  BUILD_STATE,
  BUILD_STATE_VARIANTS,
} from 'ee/work_items/components/implementation_widget/constants';
import {
  canResolveOpenQuestions,
  buildWorkplanPageUrl,
  buildWorkplanQuery,
  canImplementBuild,
  getBuildMergeRequests,
  getBuildSession,
  getBuildState,
  getBuildStatus,
  getDeveloperSessions,
  getSessionsKey,
  getVariantColor,
  getLatestDeveloperSession,
  isActiveSession,
  isDeveloperSession,
  isReadinessRelevant,
  isUpdatingMergeRequest,
  isValidReadinessScore,
  settleMergeRequestLinks,
} from 'ee/work_items/components/implementation_widget/utils';

describe('workplan utils', () => {
  describe('getVariantColor', () => {
    it.each(Object.entries(AGENT_STEP_PILL_VARIANTS))(
      'returns the "%s" color for the "%s" variant',
      (variant, expectedColor) => {
        expect(getVariantColor(variant)).toBe(expectedColor);
      },
    );

    it('uses the neutral icon color for canceled workplans', () => {
      expect(getVariantColor('neutral')).toBe('var(--gl-status-neutral-icon-color)');
    });

    describe('when the variant is unknown', () => {
      it('falls back to the placeholder color', () => {
        expect(getVariantColor('unknown')).toBe(AGENT_STEP_PILL_VARIANTS.placeholder);
      });
    });
  });

  describe('canResolveOpenQuestions', () => {
    const question = ({ answered = false, resolveNote = true } = {}) => ({
      answered,
      userPermissions: { resolveNote },
    });

    it.each`
      scenario                                      | questions                                                           | expected
      ${'there are no questions'}                   | ${[]}                                                               | ${false}
      ${'the questions are missing'}                | ${undefined}                                                        | ${false}
      ${'every question is answered'}               | ${[question({ answered: true })]}                                   | ${false}
      ${'the user cannot resolve the open one'}     | ${[question({ resolveNote: false })]}                               | ${false}
      ${'the permissions are missing'}              | ${[{ answered: false }]}                                            | ${false}
      ${'the user can resolve an open question'}    | ${[question()]}                                                     | ${true}
      ${'only an answered one could be resolved'}   | ${[question({ answered: true }), question({ resolveNote: false })]} | ${false}
      ${'one of several open ones can be resolved'} | ${[question({ resolveNote: false }), question()]}                   | ${true}
    `('returns $expected when $scenario', ({ questions, expected }) => {
      expect(canResolveOpenQuestions(questions)).toBe(expected);
    });
  });

  describe('isValidReadinessScore', () => {
    it.each([null, 0, 50, 100])('accepts %s', (score) => {
      expect(isValidReadinessScore(score)).toBe(true);
    });

    it.each([-1, 101, 50.5, undefined, NaN])('rejects %s', (score) => {
      expect(isValidReadinessScore(score)).toBe(false);
    });
  });

  describe('buildWorkplanQuery', () => {
    it.each`
      editing      | query
      ${undefined} | ${{ show: 'workplan' }}
      ${false}     | ${{ show: 'workplan' }}
      ${true}      | ${{ show: 'workplan', workplan_state: 'edit' }}
    `('returns $query when editing is $editing', ({ editing, query }) => {
      expect(buildWorkplanQuery({ editing })).toEqual(query);
    });
  });

  describe('buildWorkplanPageUrl', () => {
    it('appends show=workplan to a relative base for view mode', () => {
      expect(buildWorkplanPageUrl('/group/project/-/work_items/9')).toBe(
        '/group/project/-/work_items/9?show=workplan',
      );
    });

    it('appends the edit state to a relative base for edit mode', () => {
      expect(buildWorkplanPageUrl('/group/project/-/work_items/9', { editing: true })).toBe(
        '/group/project/-/work_items/9?show=workplan&workplan_state=edit',
      );
    });
  });

  describe('Build state', () => {
    const EARLIER = '2026-01-14T09:00:00Z';
    const LATER = '2026-01-16T09:00:00Z';
    const REVIEWER_ID = 'gid://gitlab/User/1';

    const buildDeveloperSession = (id, overrides = {}) =>
      buildSession({
        id: `gid://gitlab/Ai::DuoWorkflows::Workflow/${id}`,
        workflowDefinition: 'developer/v1',
        ...overrides,
      });

    const buildMergeRequestLink = ({
      id = 1,
      linkType = 'CREATED',
      state = 'opened',
      reviewers = [],
    } = {}) => ({
      linkType,
      mergeRequest: {
        id: `gid://gitlab/MergeRequest/${id}`,
        iid: `${id}`,
        webUrl: `/group/project/-/merge_requests/${id}`,
        state,
        reviewers: { nodes: reviewers.map((reviewer) => ({ id: reviewer })) },
      },
    });

    const session = buildDeveloperSession(1);
    const linksFor = (...links) => ({ [session.id]: links });
    const olderActiveSession = buildDeveloperSession(2, { status: 'RUNNING', createdAt: EARLIER });
    const newerActiveSession = buildDeveloperSession(3, {
      status: 'INPUT_REQUIRED',
      createdAt: LATER,
    });
    const workplanSession = buildSession({
      id: 'gid://gitlab/Ai::DuoWorkflows::Workflow/21',
      workflowDefinition: 'workplan/v1',
      status: 'RUNNING',
    });
    const unreadableLink = { linkType: 'CREATED', mergeRequest: null };

    const canImplement = (state, params = {}, build = {}) =>
      canImplementBuild({
        workItemState: 'OPEN',
        build: { state, canRestart: true, ...build },
        isLoading: false,
        ...params,
      });

    const fulfilled = (workflowNodes) => ({
      status: 'fulfilled',
      value: { data: { duoWorkflowWorkflows: { nodes: workflowNodes } } },
    });
    const fulfilledWithLinks = (links) => fulfilled([{ mergeRequestLinks: { nodes: links } }]);

    describe('BUILD_STATE_VARIANTS', () => {
      describe.each(Object.entries(BUILD_STATE_VARIANTS))(
        'when the Build state is %s',
        (state, variant) => {
          it(`has a color for its ${variant} variant`, () => {
            expect(AGENT_STEP_PILL_VARIANTS).toHaveProperty(variant);
          });
        },
      );
    });

    describe('isDeveloperSession', () => {
      describe.each`
        workflowDefinition | expected
        ${'developer/v1'}  | ${true}
        ${'workplan/v1'}   | ${false}
        ${undefined}       | ${false}
        ${null}            | ${false}
      `(
        'when the workflow definition is $workflowDefinition',
        ({ workflowDefinition, expected }) => {
          it(`returns ${expected}`, () => {
            expect(isDeveloperSession({ workflowDefinition })).toBe(expected);
          });
        },
      );
    });

    describe('isActiveSession', () => {
      describe.each`
        status              | expected
        ${'CREATED'}        | ${true}
        ${'RUNNING'}        | ${true}
        ${'INPUT_REQUIRED'} | ${true}
        ${'IDLE'}           | ${false}
        ${'FINISHED'}       | ${false}
        ${'FAILED'}         | ${false}
        ${'STOPPED'}        | ${false}
      `('when the status is $status', ({ status, expected }) => {
        it(`returns ${expected}`, () => {
          expect(isActiveSession({ status })).toBe(expected);
        });
      });

      describe.each`
        status
        ${'UNKNOWN'}
        ${''}
        ${undefined}
        ${null}
      `('when the status is not a known inactive status, such as $status', ({ status }) => {
        it('treats the session as active, so Implement stays hidden', () => {
          expect(isActiveSession({ status })).toBe(true);
        });
      });
    });

    describe('isUpdatingMergeRequest', () => {
      describe.each`
        scenario                                                       | links                                                               | expected
        ${'the session works on an open merge request'}                | ${[buildMergeRequestLink({ linkType: 'SOURCE' })]}                  | ${true}
        ${'the session works on a merged merge request'}               | ${[buildMergeRequestLink({ linkType: 'SOURCE', state: 'merged' })]} | ${false}
        ${'the session only created a merge request'}                  | ${[buildMergeRequestLink()]}                                        | ${false}
        ${'the session works on a merge request the user cannot read'} | ${[{ linkType: 'SOURCE', mergeRequest: null }]}                     | ${false}
        ${'the session has no links'}                                  | ${[]}                                                               | ${false}
      `('when $scenario', ({ links, expected }) => {
        it(`returns ${expected}`, () => {
          expect(isUpdatingMergeRequest(session, linksFor(...links))).toBe(expected);
        });
      });

      describe('when the links of the session are unknown', () => {
        it('returns false', () => {
          expect(isUpdatingMergeRequest(session, {})).toBe(false);
        });
      });
    });

    describe('getBuildMergeRequests', () => {
      describe('when the sessions link merge requests in different states and link types', () => {
        const links = linksFor(
          buildMergeRequestLink({ id: 1, state: 'opened' }),
          buildMergeRequestLink({ id: 2, state: 'merged' }),
          buildMergeRequestLink({ id: 3, state: 'closed' }),
          buildMergeRequestLink({ id: 4, linkType: 'SOURCE' }),
        );

        it('returns open and merged merge requests created by the sessions', () => {
          expect(getBuildMergeRequests([session], links).map(({ iid }) => iid)).toEqual(['1', '2']);
        });
      });

      describe('when two sessions link the same merge request', () => {
        const otherSession = buildDeveloperSession(2);
        const link = buildMergeRequestLink({ id: 1 });

        it('counts it once', () => {
          expect(
            getBuildMergeRequests([session, otherSession], {
              [session.id]: [link],
              [otherSession.id]: [link],
            }),
          ).toHaveLength(1);
        });
      });

      describe('when the user cannot read a linked merge request', () => {
        it('skips the link', () => {
          expect(getBuildMergeRequests([session], linksFor(unreadableLink))).toEqual([]);
        });
      });
    });

    describe('getBuildSession', () => {
      describe('when there are no sessions', () => {
        it('returns nothing', () => {
          expect(getBuildSession([])).toBeUndefined();
        });
      });

      describe('when an active session is older than a finished one', () => {
        const finished = buildDeveloperSession(4, { status: 'FINISHED', createdAt: LATER });

        it('returns the active session', () => {
          expect(getBuildSession([finished, olderActiveSession])).toBe(olderActiveSession);
        });
      });

      describe('when more than one session is active', () => {
        it('returns the newest active session', () => {
          expect(getBuildSession([olderActiveSession, newerActiveSession])).toBe(
            newerActiveSession,
          );
        });
      });

      describe('when no session is active', () => {
        const older = buildDeveloperSession(4, { createdAt: EARLIER });
        const latest = buildDeveloperSession(5, { status: 'FAILED', createdAt: LATER });

        it('returns the latest session', () => {
          expect(getBuildSession([older, latest])).toBe(latest);
        });
      });
    });

    describe('getBuildState', () => {
      describe('when there are no Developer sessions', () => {
        it('returns none', () => {
          expect(getBuildState([], {})).toBe(BUILD_STATE.NONE);
        });
      });

      describe.each`
        status                           | links                                                               | expected
        ${'RUNNING'}                     | ${[]}                                                               | ${BUILD_STATE.DEVELOPING}
        ${'CREATED'}                     | ${[]}                                                               | ${BUILD_STATE.DEVELOPING}
        ${'INPUT_REQUIRED'}              | ${[]}                                                               | ${BUILD_STATE.AWAITING_INPUT}
        ${'TOOL_CALL_APPROVAL_REQUIRED'} | ${[]}                                                               | ${BUILD_STATE.AWAITING_INPUT}
        ${'RUNNING'}                     | ${[buildMergeRequestLink({ linkType: 'SOURCE' })]}                  | ${BUILD_STATE.UPDATING}
        ${'RUNNING'}                     | ${[buildMergeRequestLink({ linkType: 'SOURCE', state: 'merged' })]} | ${BUILD_STATE.DEVELOPING}
        ${'FAILED'}                      | ${[buildMergeRequestLink()]}                                        | ${BUILD_STATE.FAILED}
        ${'STOPPED'}                     | ${[]}                                                               | ${BUILD_STATE.CANCELED}
        ${'FINISHED'}                    | ${[]}                                                               | ${BUILD_STATE.NEEDS_ATTENTION}
        ${'FINISHED'}                    | ${[buildMergeRequestLink({ state: 'closed' })]}                     | ${BUILD_STATE.CANCELED}
        ${'FINISHED'}                    | ${[buildMergeRequestLink()]}                                        | ${BUILD_STATE.READY_FOR_REVIEW}
        ${'FINISHED'}                    | ${[buildMergeRequestLink({ reviewers: [REVIEWER_ID] })]}            | ${BUILD_STATE.IN_REVIEW}
        ${'FINISHED'}                    | ${[buildMergeRequestLink({ state: 'merged' })]}                     | ${BUILD_STATE.MERGED}
        ${'IDLE'}                        | ${[buildMergeRequestLink()]}                                        | ${BUILD_STATE.READY_FOR_REVIEW}
      `(
        'when a $status session has $links.length merge request link(s)',
        ({ status, links, expected }) => {
          it(`returns ${expected}`, () => {
            expect(getBuildState([{ ...session, status }], linksFor(...links))).toBe(expected);
          });
        },
      );

      describe('when more than one session is active', () => {
        it('returns the state of the newest active session', () => {
          expect(getBuildState([olderActiveSession, newerActiveSession], {})).toBe(
            BUILD_STATE.AWAITING_INPUT,
          );
        });
      });

      describe('when any open merge request has no reviewers', () => {
        const links = linksFor(
          buildMergeRequestLink({ id: 1, reviewers: [REVIEWER_ID] }),
          buildMergeRequestLink({ id: 2 }),
        );

        it('returns ready for review', () => {
          expect(getBuildState([session], links)).toBe(BUILD_STATE.READY_FOR_REVIEW);
        });
      });

      describe('when some merge requests are merged and others are open', () => {
        const links = linksFor(
          buildMergeRequestLink({ id: 1, state: 'merged' }),
          buildMergeRequestLink({ id: 2, reviewers: [REVIEWER_ID] }),
        );

        it('returns the state of the open merge requests', () => {
          expect(getBuildState([session], links)).toBe(BUILD_STATE.IN_REVIEW);
        });
      });

      describe('when an active session is newer than a finished one', () => {
        const finishedSession = buildDeveloperSession(4, {
          status: 'FINISHED',
          createdAt: EARLIER,
        });
        const runningSession = buildDeveloperSession(5, { status: 'RUNNING', createdAt: LATER });

        it('returns the state of the active session', () => {
          expect(getBuildState([finishedSession, runningSession], {})).toBe(BUILD_STATE.DEVELOPING);
        });
      });

      describe.each`
        status       | expected
        ${'FAILED'}  | ${BUILD_STATE.FAILED}
        ${'STOPPED'} | ${BUILD_STATE.CANCELED}
      `(
        'when the latest session ended as $status after an earlier one opened a merge request',
        ({ status, expected }) => {
          const olderSession = buildDeveloperSession(4, {
            status: 'FINISHED',
            createdAt: EARLIER,
          });
          const latestSession = buildDeveloperSession(5, { status, createdAt: LATER });

          it(`returns ${expected}`, () => {
            expect(
              getBuildState([olderSession, latestSession], {
                [olderSession.id]: [buildMergeRequestLink()],
              }),
            ).toBe(expected);
          });
        },
      );

      describe('when the merge requests of an earlier session were closed', () => {
        const earlierSession = buildDeveloperSession(4, { createdAt: EARLIER });

        it('returns canceled', () => {
          expect(
            getBuildState([session, earlierSession], {
              [earlierSession.id]: [buildMergeRequestLink({ state: 'closed' })],
            }),
          ).toBe(BUILD_STATE.CANCELED);
        });
      });
    });

    describe('getDeveloperSessions', () => {
      describe('when the sessions mix flows', () => {
        it('returns only the Developer flow sessions', () => {
          expect(getDeveloperSessions([session, workplanSession])).toEqual([session]);
        });
      });

      describe('when there are no sessions', () => {
        it('returns an empty list', () => {
          expect(getDeveloperSessions()).toEqual([]);
        });
      });
    });

    describe('getSessionsKey', () => {
      describe('when a session changes status', () => {
        it('changes the key', () => {
          expect(getSessionsKey([olderActiveSession])).not.toBe(
            getSessionsKey([{ ...olderActiveSession, status: 'FINISHED' }]),
          );
        });
      });
    });

    describe('getBuildStatus', () => {
      const finishedSession = { ...session, status: 'FINISHED' };

      const statusFor = (params = {}) =>
        getBuildStatus({
          sessions: [finishedSession, workplanSession],
          mergeRequestLinksBySession: linksFor(buildMergeRequestLink()),
          linksLoadedFor: getSessionsKey([finishedSession]),
          hasLinksError: false,
          settledState: null,
          ...params,
        });

      describe('when the links of the current sessions have loaded', () => {
        it('derives the Build state from the links', () => {
          expect(statusFor()).toMatchObject({
            isLoading: false,
            build: {
              state: BUILD_STATE.READY_FOR_REVIEW,
              mergeRequests: [expect.objectContaining({ iid: '1' })],
              sessionId: 1,
              workplanSessionId: 21,
              hasError: false,
            },
          });
        });
      });

      describe('when the failed session was already restarted', () => {
        it('sets canRestart to false', () => {
          const failedSession = {
            ...session,
            status: 'FAILED',
            userPermissions: { restartDuoWorkflow: true },
            restartedAs: { id: 'gid://gitlab/Ai::DuoWorkflows::Workflow/2', webPath: '/2' },
          };

          expect(
            statusFor({ sessions: [failedSession], linksLoadedFor: null }).build.canRestart,
          ).toBe(false);
        });
      });

      describe.each`
        scenario                            | userPermissions                  | canRestart
        ${'the user can restart it'}        | ${{ restartDuoWorkflow: true }}  | ${true}
        ${'the user cannot restart it'}     | ${{ restartDuoWorkflow: false }} | ${false}
        ${'the permissions are not loaded'} | ${undefined}                     | ${false}
      `('when $scenario', ({ userPermissions, canRestart }) => {
        it(`sets canRestart to ${canRestart}`, () => {
          const failedSession = {
            ...session,
            status: 'FAILED',
            userPermissions,
            restartedAs: null,
          };

          expect(
            statusFor({ sessions: [failedSession], linksLoadedFor: null }).build.canRestart,
          ).toBe(canRestart);
        });
      });

      describe.each`
        sessions
        ${null}
        ${undefined}
      `('when the sessions are $sessions because they have not loaded', ({ sessions }) => {
        it('reports the Build state as pending', () => {
          expect(statusFor({ sessions })).toMatchObject({
            isLoading: true,
            build: { state: BUILD_STATE.PENDING },
          });
        });
      });

      describe('when the links of the current sessions are still loading', () => {
        describe('when no Build state has settled yet', () => {
          it('reports the Build state as pending', () => {
            expect(statusFor({ linksLoadedFor: null }).build.state).toBe(BUILD_STATE.PENDING);
          });
        });

        describe('when a Build state has settled', () => {
          it('keeps the settled Build state', () => {
            expect(
              statusFor({ linksLoadedFor: null, settledState: BUILD_STATE.DEVELOPING }).build.state,
            ).toBe(BUILD_STATE.DEVELOPING);
          });
        });
      });

      describe('when there are no Developer flow sessions', () => {
        it('reports no implementation without waiting on links', () => {
          expect(statusFor({ sessions: [workplanSession], linksLoadedFor: null })).toMatchObject({
            isLoading: false,
            build: { state: BUILD_STATE.NONE, sessionId: null },
          });
        });
      });

      describe('when loading the links failed', () => {
        it('reports the error', () => {
          expect(statusFor({ hasLinksError: true }).build.hasError).toBe(true);
        });
      });

      describe.each`
        status       | state
        ${'FAILED'}  | ${BUILD_STATE.FAILED}
        ${'STOPPED'} | ${BUILD_STATE.CANCELED}
      `('when the Developer flow session is $status', ({ status, state }) => {
        it('derives the Build state without waiting on links', () => {
          expect(
            statusFor({
              sessions: [{ ...session, status }, workplanSession],
              linksLoadedFor: null,
            }),
          ).toMatchObject({ isLoading: false, build: { state } });
        });
      });
    });

    describe('isReadinessRelevant', () => {
      describe.each`
        state                           | expected
        ${BUILD_STATE.NONE}             | ${true}
        ${BUILD_STATE.FAILED}           | ${true}
        ${BUILD_STATE.CANCELED}         | ${true}
        ${BUILD_STATE.PENDING}          | ${false}
        ${BUILD_STATE.DEVELOPING}       | ${false}
        ${BUILD_STATE.READY_FOR_REVIEW} | ${false}
        ${BUILD_STATE.MERGED}           | ${false}
        ${'unknown'}                    | ${false}
        ${''}                           | ${false}
        ${undefined}                    | ${false}
        ${null}                         | ${false}
      `('when the Build state is $state', ({ state, expected }) => {
        it(`returns ${expected}`, () => {
          expect(isReadinessRelevant({ state })).toBe(expected);
        });
      });
    });

    describe('canImplementBuild', () => {
      describe.each`
        state                           | expected
        ${BUILD_STATE.NONE}             | ${true}
        ${BUILD_STATE.CANCELED}         | ${true}
        ${BUILD_STATE.PENDING}          | ${false}
        ${BUILD_STATE.DEVELOPING}       | ${false}
        ${BUILD_STATE.FAILED}           | ${false}
        ${BUILD_STATE.READY_FOR_REVIEW} | ${false}
        ${'unknown'}                    | ${false}
        ${''}                           | ${false}
        ${undefined}                    | ${false}
        ${null}                         | ${false}
      `('when the Build state is $state', ({ state, expected }) => {
        it(`returns ${expected}`, () => {
          expect(canImplement(state)).toBe(expected);
        });
      });

      describe('when the Build state is failed and the user cannot restart the session', () => {
        it('returns true', () => {
          expect(canImplement(BUILD_STATE.FAILED, {}, { canRestart: false })).toBe(true);
        });
      });

      describe('when the Build state is still loading', () => {
        it('returns false', () => {
          expect(canImplement(BUILD_STATE.NONE, { isLoading: true })).toBe(false);
        });
      });

      describe('when the work item is closed', () => {
        it('returns false', () => {
          expect(canImplement(BUILD_STATE.NONE, { workItemState: 'CLOSED' })).toBe(false);
        });
      });
    });

    describe('settleMergeRequestLinks', () => {
      const otherSession = buildDeveloperSession(2);
      const link = buildMergeRequestLink();
      const error = new Error('boom');
      const rejected = { status: 'rejected', reason: error };

      describe('when every request succeeds', () => {
        it('returns the links of each session without errors', () => {
          expect(
            settleMergeRequestLinks(
              [session, otherSession],
              [fulfilledWithLinks([link]), fulfilledWithLinks([])],
            ),
          ).toEqual({
            linksBySession: { [session.id]: [link], [otherSession.id]: [] },
            errors: [],
          });
        });
      });

      describe('when a request fails', () => {
        describe('when the session had links before', () => {
          it('keeps its previous links and returns the error', () => {
            expect(
              settleMergeRequestLinks([session, otherSession], [fulfilledWithLinks([]), rejected], {
                [otherSession.id]: [link],
              }),
            ).toEqual({
              linksBySession: { [session.id]: [], [otherSession.id]: [link] },
              errors: [error],
            });
          });
        });

        describe('when the session had no links before', () => {
          it('leaves its links unknown and returns the error', () => {
            expect(
              settleMergeRequestLinks([session, otherSession], [fulfilledWithLinks([]), rejected]),
            ).toEqual({
              linksBySession: { [session.id]: [] },
              errors: [error],
            });
          });
        });
      });

      describe('when a response has no workflow', () => {
        it('returns no links for the session', () => {
          expect(settleMergeRequestLinks([session], [fulfilled([])]).linksBySession).toEqual({
            [session.id]: [],
          });
        });
      });
    });
  });

  describe('getLatestDeveloperSession', () => {
    const olderSession = {
      id: 1,
      workflowDefinition: 'developer/v1',
      createdAt: '2026-01-15T09:00:00Z',
    };
    const newerSession = {
      id: 2,
      workflowDefinition: 'developer/v1',
      createdAt: '2026-01-16T09:00:00Z',
    };
    const newestWorkplanSession = {
      id: 3,
      workflowDefinition: 'workplan/v1',
      createdAt: '2026-01-17T09:00:00Z',
    };

    describe('when there are no Developer flow sessions', () => {
      it('returns nothing', () => {
        expect(getLatestDeveloperSession([newestWorkplanSession])).toBeUndefined();
      });
    });

    describe('when there are Developer flow sessions', () => {
      it('returns the most recently created one', () => {
        expect(getLatestDeveloperSession([olderSession, newestWorkplanSession, newerSession])).toBe(
          newerSession,
        );
      });
    });
  });
});
