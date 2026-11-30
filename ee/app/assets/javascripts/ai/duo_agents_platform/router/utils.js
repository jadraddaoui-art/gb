import {
  AGENT_PLATFORM_PROJECT_PAGE,
  AGENT_PLATFORM_GROUP_PAGE,
  AGENT_PLATFORM_USER_PAGE,
  AGENT_PLATFORM_SIDE_PANEL_PAGE,
} from '../constants';
import ProjectAgentsPlatformIndex from '../namespace/project/project_agents_platform_index.vue';
import userAgentsPlatformIndex from '../namespace/user/user_agents_platform_index.vue';
import AgentSessionInbox from '../panel/agent_session_inbox.vue';
import ProjectMcpServersIndex from '../namespace/project/project_mcp_servers_index.vue';
import GroupMcpServersIndex from '../namespace/group/group_mcp_servers_index.vue';
import {
  AGENTS_PLATFORM_INDEX_ROUTE,
  AGENTIC_CHAT_HISTORY_ROUTE,
  AGENTIC_CHAT_NEW_ROUTE,
  AGENTIC_CHAT_SHOW_ROUTE,
  CLASSIC_CHAT_HISTORY_ROUTE,
  CLASSIC_CHAT_NEW_ROUTE,
  CLASSIC_CHAT_SHOW_ROUTE,
  MFE_POC_ROUTE,
  MFE_POC_NEW_ROUTE,
} from './constants';

export const getNamespaceIndexComponent = (namespace) => {
  if (!namespace) {
    throw new Error(`The namespace argument must be passed to the Vue Router`);
  }

  const componentMappings = {
    [AGENT_PLATFORM_PROJECT_PAGE]: ProjectAgentsPlatformIndex,
    [AGENT_PLATFORM_USER_PAGE]: userAgentsPlatformIndex,
    [AGENT_PLATFORM_SIDE_PANEL_PAGE]: AgentSessionInbox,
  };

  return componentMappings[namespace];
};

export const getMcpServersIndexComponent = (namespace) => {
  if (!namespace) {
    throw new Error(`The namespace argument must be passed to the Vue Router`);
  }

  const componentMappings = {
    [AGENT_PLATFORM_PROJECT_PAGE]: ProjectMcpServersIndex,
    [AGENT_PLATFORM_GROUP_PAGE]: GroupMcpServersIndex,
  };

  return componentMappings[namespace];
};

let previousRoute = null;
export const getPreviousRoute = () => previousRoute;
export const setPreviousRoute = (route) => {
  previousRoute = route;
};

/**
 * Whether the MFE POC takes over the Chat tab. Needs the feature flag and a
 * source for the remote: same-origin assets (local mode) or an explicitly
 * configured server origin. Without either the native chat path is used, so
 * nothing fetches a missing remote. Rails specs keep the flag off by default.
 * @param {Object} options
 * @param {boolean} options.mfeLocalMode - Serve the remote from the monolith's assets
 * @param {string|null} options.mfeServerOrigin - Origin serving mf-manifest.json
 * @returns {boolean}
 */
export const isMfePocEnabled = ({ mfeLocalMode = false, mfeServerOrigin = null } = {}) =>
  Boolean(window.gon?.features?.mfeDuoChatPoc) && (mfeLocalMode || Boolean(mfeServerOrigin));

// Agentic chat routes and the MFE route that replaces each while the POC is on.
// Only agentic chat moves to the MFE; classic chat stays native. Components that
// navigate to an agentic chat route themselves (the history view selecting a
// thread or starting a new chat, the SHOW_NEW_CHAT event) are redirected by the
// panel router rather than taught about the MFE.
const MFE_POC_ROUTE_REDIRECTS = {
  [AGENTIC_CHAT_SHOW_ROUTE]: MFE_POC_ROUTE,
  [AGENTIC_CHAT_NEW_ROUTE]: MFE_POC_NEW_ROUTE,
};

/**
 * Returns the MFE route that replaces a native chat route, if any.
 * @param {string} routeName - The route being navigated to
 * @returns {string|null} The MFE route name, or null to keep the route
 */
export const getMfePocRedirect = (routeName) => MFE_POC_ROUTE_REDIRECTS[routeName] ?? null;

/**
 * Returns the default route name for a given tab and chat mode.
 * @param {string} tab - The tab name ('chat', 'sessions', 'suggestions')
 * @param {boolean} isAgenticMode - Whether agentic mode is enabled
 * @param {boolean} mfePocEnabled - Whether the MFE POC replaces agentic chat
 * @returns {string} The route name to navigate to
 */
export const getDefaultRouteForTab = (tab, isAgenticMode, mfePocEnabled = false) => {
  // When the MFE POC is enabled it serves agentic chat; classic chat and both
  // history views stay native.
  if (mfePocEnabled && isAgenticMode) {
    if (tab === 'new') return MFE_POC_NEW_ROUTE;
    if (tab === 'chat') return MFE_POC_ROUTE;
  }

  switch (tab) {
    case 'chat':
      return isAgenticMode ? AGENTIC_CHAT_SHOW_ROUTE : CLASSIC_CHAT_SHOW_ROUTE;
    case 'new':
      return isAgenticMode ? AGENTIC_CHAT_NEW_ROUTE : CLASSIC_CHAT_NEW_ROUTE;
    case 'history':
      return isAgenticMode ? AGENTIC_CHAT_HISTORY_ROUTE : CLASSIC_CHAT_HISTORY_ROUTE;
    case 'sessions':
      return AGENTS_PLATFORM_INDEX_ROUTE;
    default:
      return isAgenticMode ? AGENTIC_CHAT_SHOW_ROUTE : CLASSIC_CHAT_SHOW_ROUTE;
  }
};
