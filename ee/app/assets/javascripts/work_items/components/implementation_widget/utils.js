import { maxBy, uniqBy } from 'lodash-es';
import { getIdFromGraphQLId } from '~/graphql_shared/utils';
import { n__, sprintf } from '~/locale';
import { objectToQuery } from '~/lib/utils/url_utility';
import { InternalEvents } from '~/tracking';
import { DETAIL_VIEW_QUERY_PARAM_NAME, STATE_CLOSED } from '~/work_items/constants';
import { DUO_WORKFLOW_DEVELOPER_DEFINITION } from 'ee/ai/constants';
import {
  AGENT_PLATFORM_STATUS_FAILED,
  AGENT_PLATFORM_STATUS_STOPPED,
  WORKFLOW_AWAITING_INPUT_STATUSES,
  WORKFLOW_INACTIVE_STATUSES,
} from 'ee/ai/duo_agents_platform/constants';
import { WORKPLAN_FLOW_REFERENCE } from 'ee/work_items/utils';
import {
  AGENT_STEP_PILL_VARIANTS,
  BUILD_MERGE_REQUEST_STATES,
  BUILD_STATE,
  BUILD_STATES_ENDED_EARLY,
  MERGE_REQUEST_LINK_TYPE_CREATED,
  MERGE_REQUEST_LINK_TYPE_SOURCE,
  MERGE_REQUEST_STATE_OPENED,
  MERGE_REQUEST_UNIQUE_KEY,
  PROMISE_STATUS_FULFILLED,
  PROMISE_STATUS_REJECTED,
  READINESS_SCORE_MIN,
  READINESS_SCORE_MAX,
  WORKPLAN_PANEL_URL_VALUE,
  WORKPLAN_STATE_PARAM,
  WORKPLAN_STATE_EDIT,
} from './constants';

export const getVariantColor = (variant) =>
  AGENT_STEP_PILL_VARIANTS[variant] ?? AGENT_STEP_PILL_VARIANTS.placeholder;

export const getAwaitingInputLabel = (count) =>
  sprintf(
    n__(
      'AgentPlan|Awaiting input (%{count} question)',
      'AgentPlan|Awaiting input (%{count} questions)',
      count,
    ),
    { count },
  );

export const canResolveOpenQuestions = (questions = []) =>
  questions.some(({ answered, userPermissions }) => !answered && userPermissions?.resolveNote);

export const isValidReadinessScore = (score) =>
  score === null ||
  (Number.isInteger(score) && score >= READINESS_SCORE_MIN && score <= READINESS_SCORE_MAX);

export const trackWorkplanImplement = (surface, readinessScore) => {
  InternalEvents.trackEvent('click_work_item_workplan_implement', {
    property: surface,
    ...(Number.isFinite(readinessScore) && { value: readinessScore }),
  });
};

export const buildWorkplanQuery = ({ editing = false } = {}) => ({
  [DETAIL_VIEW_QUERY_PARAM_NAME]: WORKPLAN_PANEL_URL_VALUE,
  ...(editing && { [WORKPLAN_STATE_PARAM]: WORKPLAN_STATE_EDIT }),
});

// workItemWebUrl is relative, so build the query string directly rather than
// through setUrlParams, which cannot parse a relative URL.
export const buildWorkplanPageUrl = (base, { editing = false } = {}) =>
  `${base}?${objectToQuery(buildWorkplanQuery({ editing }))}`;

export const trackWorkplanCreateManually = (surface) => {
  InternalEvents.trackEvent('click_work_item_workplan_create_manually', { property: surface });
};

export const isDeveloperSession = (session) =>
  session?.workflowDefinition === DUO_WORKFLOW_DEVELOPER_DEFINITION;

// A continuable Developer session rests in IDLE between turns, so it is done working.
export const isActiveSession = (session) => !WORKFLOW_INACTIVE_STATUSES.includes(session.status);

const getMergeRequestsByLinkType = (links = [], desiredLinkType) =>
  links
    .filter((link) => link.linkType === desiredLinkType && link.mergeRequest)
    .map((link) => link.mergeRequest);

/**
 * Merge requests the Developer flow created for the work item, across all of its sessions.
 *
 * @param {Array} sessions Developer flow sessions of the work item
 * @param {Object} mergeRequestLinksBySession `mergeRequestLinks` nodes, keyed by session ID
 * @returns {Array} Open and merged merge requests, without duplicates
 */
export const getBuildMergeRequests = (sessions, mergeRequestLinksBySession) =>
  uniqBy(
    sessions.flatMap((session) =>
      getMergeRequestsByLinkType(
        mergeRequestLinksBySession[session.id],
        MERGE_REQUEST_LINK_TYPE_CREATED,
      ),
    ),
    MERGE_REQUEST_UNIQUE_KEY,
  ).filter((mergeRequest) => BUILD_MERGE_REQUEST_STATES.includes(mergeRequest.state));

const sortByLatest = (sessions) =>
  [...sessions].sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt));

export const getLatestDeveloperSession = (sessions = []) =>
  maxBy(
    sessions.filter((session) => isDeveloperSession(session)),
    (session) => Date.parse(session.createdAt),
  );

/**
 * The Developer flow session the Build segment points to: the active one, or else the latest.
 *
 * @param {Array} sessions Developer flow sessions of the work item
 * @returns {Object|undefined}
 */
export const getBuildSession = (sessions = []) => {
  const latestSessions = sortByLatest(sessions);

  return latestSessions.find((session) => isActiveSession(session)) ?? latestSessions[0];
};

/**
 * Whether the session works on an open merge request it was started from.
 *
 * @param {Object} session Developer flow session
 * @param {Object} mergeRequestLinksBySession `mergeRequestLinks` nodes, keyed by session ID
 * @returns {Boolean}
 */
export const isUpdatingMergeRequest = (session, mergeRequestLinksBySession = {}) =>
  getMergeRequestsByLinkType(
    mergeRequestLinksBySession[session.id],
    MERGE_REQUEST_LINK_TYPE_SOURCE,
  ).some((mergeRequest) => mergeRequest.state === MERGE_REQUEST_STATE_OPENED);

const getActiveBuildState = (session, mergeRequestLinksBySession) => {
  if (WORKFLOW_AWAITING_INPUT_STATUSES.includes(session.status)) {
    return BUILD_STATE.AWAITING_INPUT;
  }

  return isUpdatingMergeRequest(session, mergeRequestLinksBySession)
    ? BUILD_STATE.UPDATING
    : BUILD_STATE.DEVELOPING;
};

const getEndedSessionState = ({ status }) => {
  if (status === AGENT_PLATFORM_STATUS_FAILED) return BUILD_STATE.FAILED;
  if (status === AGENT_PLATFORM_STATUS_STOPPED) return BUILD_STATE.CANCELED;
  return null;
};

const getFinishedBuildState = (sessions, mergeRequestLinksBySession) => {
  const mergeRequests = getBuildMergeRequests(sessions, mergeRequestLinksBySession);
  const hasCreatedMergeRequests = sessions.some(
    (session) =>
      getMergeRequestsByLinkType(
        mergeRequestLinksBySession[session.id],
        MERGE_REQUEST_LINK_TYPE_CREATED,
      ).length > 0,
  );

  // With merge requests created but none left open or merged, they were all closed,
  // which is how an implementation is discarded. With none created, Duo stopped short,
  // usually on a question it asked in the session.
  if (!mergeRequests.length) {
    return hasCreatedMergeRequests ? BUILD_STATE.CANCELED : BUILD_STATE.NEEDS_ATTENTION;
  }

  const openMergeRequests = mergeRequests.filter(
    (mergeRequest) => mergeRequest.state === MERGE_REQUEST_STATE_OPENED,
  );

  if (!openMergeRequests.length) {
    return BUILD_STATE.MERGED;
  }

  // Any open merge request without reviewers is still the user's move.
  const isAwaitingReviewers = openMergeRequests.some(
    (mergeRequest) => !mergeRequest.reviewers?.nodes?.length,
  );

  return isAwaitingReviewers ? BUILD_STATE.READY_FOR_REVIEW : BUILD_STATE.IN_REVIEW;
};

/**
 * Derives the Build state of a work item from its Developer flow sessions.
 *
 * @param {Array} sessions Developer flow sessions of the work item
 * @param {Object} mergeRequestLinksBySession `mergeRequestLinks` nodes, keyed by session ID
 * @returns {String} One of `BUILD_STATE`
 */
export const getBuildState = (sessions = [], mergeRequestLinksBySession = {}) => {
  if (!sessions.length) {
    return BUILD_STATE.NONE;
  }

  const buildSession = getBuildSession(sessions);

  if (isActiveSession(buildSession)) {
    return getActiveBuildState(buildSession, mergeRequestLinksBySession);
  }

  return (
    getEndedSessionState(buildSession) ??
    getFinishedBuildState(sessions, mergeRequestLinksBySession)
  );
};

export const getDeveloperSessions = (sessions = []) =>
  sessions.filter((session) => isDeveloperSession(session));

export const getSessionsKey = (sessions = []) =>
  sessions.map(({ id, status }) => `${id}:${status}`).join(',');

const getActiveWorkplanSession = (sessions) =>
  sessions.find(
    (session) => session.workflowDefinition === WORKPLAN_FLOW_REFERENCE && isActiveSession(session),
  );

/**
 * Derives what the Build segment shows from the work item's sessions.
 *
 * Until the links of the current sessions load, the derived state can be wrong, so it keeps
 * the last settled state, or reports `pending` on the first load.
 *
 * @param {Object} params
 * @param {Array|null} params.sessions All agent sessions of the work item, `null` or `undefined` until loaded
 * @param {Object} params.mergeRequestLinksBySession `mergeRequestLinks` nodes, keyed by session ID
 * @param {String|null} params.linksLoadedFor Sessions key the links were last loaded for
 * @param {Boolean} params.hasLinksError Whether loading the links failed
 * @param {String|null} params.settledState Last Build state derived from loaded links
 * @returns {{ build: Object, isLoading: Boolean }}
 */
export const getBuildStatus = ({
  sessions,
  mergeRequestLinksBySession,
  linksLoadedFor,
  hasLinksError,
  settledState,
}) => {
  const developerSessions = getDeveloperSessions(sessions ?? []);
  const buildSession = getBuildSession(developerSessions);
  const needsLinks = Boolean(buildSession) && !getEndedSessionState(buildSession);
  const isLoading =
    !sessions || (needsLinks && linksLoadedFor !== getSessionsKey(developerSessions));
  const workplanSession = getActiveWorkplanSession(sessions ?? []);

  return {
    isLoading,
    build: {
      state: isLoading
        ? (settledState ?? BUILD_STATE.PENDING)
        : getBuildState(developerSessions, mergeRequestLinksBySession),
      mergeRequests: getBuildMergeRequests(developerSessions, mergeRequestLinksBySession),
      sessionId: buildSession ? getIdFromGraphQLId(buildSession.id) : null,
      // Only the user who started a session can restart it, and only once.
      canRestart:
        Boolean(buildSession?.userPermissions?.restartDuoWorkflow) && !buildSession?.restartedAs,
      workplanSessionId: workplanSession ? getIdFromGraphQLId(workplanSession.id) : null,
      hasError: hasLinksError,
    },
  };
};

/**
 * Readiness only matters before Build starts, or after the implementation failed or was canceled.
 *
 * @param {Object} build Build status from `getBuildStatus`
 * @returns {Boolean}
 */
export const isReadinessRelevant = (build) =>
  build.state === BUILD_STATE.NONE || BUILD_STATES_ENDED_EARLY.includes(build.state);

/**
 * Whether `Implement` can start a Developer flow for the work item.
 *
 * @param {Object} params
 * @param {String} params.workItemState State of the work item
 * @param {Object} params.build Build status from `getBuildStatus`
 * @param {Boolean} params.isLoading Whether the Build state is still loading
 * @returns {Boolean}
 */
export const canImplementBuild = ({ workItemState, build, isLoading }) =>
  workItemState !== STATE_CLOSED &&
  !isLoading &&
  ([BUILD_STATE.NONE, BUILD_STATE.CANCELED].includes(build.state) ||
    // A failed implementation that the user cannot restart can only start again from `Implement`.
    (build.state === BUILD_STATE.FAILED && !build.canRestart));

const getLinksFromResponse = ({ data }) =>
  data?.duoWorkflowWorkflows?.nodes?.[0]?.mergeRequestLinks?.nodes ?? [];

/**
 * Settles the per-session results of the merge request links requests.
 *
 * A failed request keeps the previous links of its session, so the caller can hold the
 * last settled state instead of reading the failure as no merge requests.
 *
 * @param {Array} sessions Developer flow sessions the links were requested for
 * @param {Array} results `Promise.allSettled` results, in the order of `sessions`
 * @param {Object} previousLinks Links of the previous request, keyed by session ID
 * @returns {{ linksBySession: Object, errors: Array }}
 */
export const settleMergeRequestLinks = (sessions, results, previousLinks = {}) => {
  const linksBySession = {};

  sessions.forEach(({ id }, index) => {
    const { status, value } = results[index];
    const isFulfilled = status === PROMISE_STATUS_FULFILLED;
    const links = isFulfilled ? getLinksFromResponse(value) : previousLinks[id];

    if (links) linksBySession[id] = links;
  });

  return {
    linksBySession,
    errors: results
      .filter(({ status }) => status === PROMISE_STATUS_REJECTED)
      .map(({ reason }) => reason),
  };
};
