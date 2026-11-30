import {
  isApprovalPendingReadOnlyWebSession,
  readOnlyWebSessionApproveHint,
} from 'ee/ai/duo_agents_platform/panel/read_only_sessions';

describe('read only web sessions', () => {
  describe('isApprovalPendingReadOnlyWebSession', () => {
    it.each`
      sourceType               | status                           | expected
      ${'DUO_CLI_INTERACTIVE'} | ${'TOOL_CALL_APPROVAL_REQUIRED'} | ${true}
      ${'IDE_EXTENSION'}       | ${'PLAN_APPROVAL_REQUIRED'}      | ${true}
      ${'IDE_EXTENSION'}       | ${'INPUT_REQUIRED'}              | ${false}
      ${'SLACK'}               | ${'TOOL_CALL_APPROVAL_REQUIRED'} | ${false}
    `('returns $expected for $sourceType in $status', ({ sourceType, status, expected }) => {
      expect(isApprovalPendingReadOnlyWebSession({ sourceType, status })).toBe(expected);
    });
  });

  describe('readOnlyWebSessionApproveHint', () => {
    it('picks the approval hint by source', () => {
      expect(readOnlyWebSessionApproveHint({ sourceType: 'DUO_CLI_INTERACTIVE' })).toBe(
        'Approve in the CLI',
      );
      expect(readOnlyWebSessionApproveHint({ sourceType: 'IDE_EXTENSION' })).toBe(
        'Approve in the IDE',
      );
    });
  });
});
