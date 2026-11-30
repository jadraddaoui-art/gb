import {
  createDuoChatEvent,
  parseDuoChatEvent,
  DUO_CHAT_EVENT_TYPES,
  DUO_CHAT_EVENT_TOOL_REQUESTED,
  DUO_CHAT_EVENT_TOOL_COMPLETED,
  DUO_CHAT_EVENT_TOOL_FAILED,
  DUO_CHAT_EVENT_SESSION_SHOW,
  DUO_CHAT_EVENT_HISTORY_SHOW,
  DUO_CHAT_EVENT_HEADER_TITLE_CHANGED,
  DUO_CHAT_EVENT_HEADER_SUBTITLE_CHANGED,
} from 'ee/ai/duo_agentic_chat/contract/events';
import { DUO_CHAT_CONTRACT_VERSION } from 'ee/ai/duo_agentic_chat/contract/version';

describe('Duo Chat contract events', () => {
  it('lists every event type', () => {
    expect(DUO_CHAT_EVENT_TYPES).toEqual([
      DUO_CHAT_EVENT_TOOL_REQUESTED,
      DUO_CHAT_EVENT_TOOL_COMPLETED,
      DUO_CHAT_EVENT_TOOL_FAILED,
      DUO_CHAT_EVENT_SESSION_SHOW,
      DUO_CHAT_EVENT_HISTORY_SHOW,
      DUO_CHAT_EVENT_HEADER_TITLE_CHANGED,
      DUO_CHAT_EVENT_HEADER_SUBTITLE_CHANGED,
    ]);
  });

  describe.each`
    description                  | type                                      | payload
    ${'a tool request'}          | ${DUO_CHAT_EVENT_TOOL_REQUESTED}          | ${{ messageId: 'msg-1', name: 'set_form_permissions' }}
    ${'a tool completion'}       | ${DUO_CHAT_EVENT_TOOL_COMPLETED}          | ${{ messageId: 'msg-1', name: 'set_form_permissions', args: { select: ['read_api'] } }}
    ${'a tool failure'}          | ${DUO_CHAT_EVENT_TOOL_FAILED}             | ${{ messageId: 'msg-1', name: 'set_form_permissions', content: 'Boom' }}
    ${'a session by numeric id'} | ${DUO_CHAT_EVENT_SESSION_SHOW}            | ${{ id: 42 }}
    ${'a session by string id'}  | ${DUO_CHAT_EVENT_SESSION_SHOW}            | ${{ id: '42' }}
    ${'a history request'}       | ${DUO_CHAT_EVENT_HISTORY_SHOW}            | ${{}}
    ${'a title change'}          | ${DUO_CHAT_EVENT_HEADER_TITLE_CHANGED}    | ${{ title: 'My thread' }}
    ${'a title reset'}           | ${DUO_CHAT_EVENT_HEADER_TITLE_CHANGED}    | ${{ title: null }}
    ${'a subtitle change'}       | ${DUO_CHAT_EVENT_HEADER_SUBTITLE_CHANGED} | ${{ subtitle: '' }}
  `('accepts $description', ({ type, payload }) => {
    it('returns the parsed event', () => {
      const result = parseDuoChatEvent(createDuoChatEvent(type, payload));

      expect(result.success).toBe(true);
      expect(result.data).toEqual({ version: DUO_CHAT_CONTRACT_VERSION, type, payload });
    });
  });

  describe.each`
    description                      | event
    ${'an unknown type'}             | ${createDuoChatEvent('chat.exploded', {})}
    ${'an unknown version'}          | ${{ version: 999, type: DUO_CHAT_EVENT_HISTORY_SHOW, payload: {} }}
    ${'a tool event without a name'} | ${createDuoChatEvent(DUO_CHAT_EVENT_TOOL_COMPLETED, { messageId: 'msg-1' })}
    ${'a session without an id'}     | ${createDuoChatEvent(DUO_CHAT_EVENT_SESSION_SHOW, {})}
    ${'a session with id 0'}         | ${createDuoChatEvent(DUO_CHAT_EVENT_SESSION_SHOW, { id: 0 })}
  `('rejects $description', ({ event }) => {
    it('returns an error', () => {
      expect(parseDuoChatEvent(event).success).toBe(false);
    });
  });
});
