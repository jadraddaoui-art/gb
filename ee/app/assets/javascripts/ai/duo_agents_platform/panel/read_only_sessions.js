import { s__ } from '~/locale';
import { isApprovalPendingCliSession, isCliSession } from './cli_sessions';
import { isApprovalPendingIdeSession } from './ide_sessions';

export const isApprovalPendingReadOnlyWebSession = (session) =>
  isApprovalPendingCliSession(session) || isApprovalPendingIdeSession(session);

export const readOnlyWebSessionApproveHint = (session) =>
  isCliSession(session)
    ? s__('DuoAgentPlatform|Approve in the CLI')
    : s__('DuoAgentPlatform|Approve in the IDE');
