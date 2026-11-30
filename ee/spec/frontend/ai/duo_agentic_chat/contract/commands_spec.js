import {
  createDuoChatCommand,
  parseDuoChatCommand,
  DUO_CHAT_COMMAND_TYPES,
  DUO_CHAT_COMMAND_PROMPT_SEND,
  DUO_CHAT_COMMAND_CHAT_START,
  DUO_CHAT_COMMAND_INPUT_FOCUS,
  DUO_CHAT_COMMAND_CONTEXT_SET,
} from 'ee/ai/duo_agentic_chat/contract/commands';
import { DUO_CHAT_CONTRACT_VERSION } from 'ee/ai/duo_agentic_chat/contract/version';

const contextItem = { category: 'form_context', content: '{"a":1}', metadata: '{}' };

describe('Duo Chat contract commands', () => {
  it('lists every command type', () => {
    expect(DUO_CHAT_COMMAND_TYPES).toEqual([
      DUO_CHAT_COMMAND_PROMPT_SEND,
      DUO_CHAT_COMMAND_CHAT_START,
      DUO_CHAT_COMMAND_INPUT_FOCUS,
      DUO_CHAT_COMMAND_CONTEXT_SET,
    ]);
  });

  it('wraps the payload in a versioned envelope', () => {
    expect(createDuoChatCommand(DUO_CHAT_COMMAND_INPUT_FOCUS)).toEqual({
      version: DUO_CHAT_CONTRACT_VERSION,
      type: DUO_CHAT_COMMAND_INPUT_FOCUS,
      payload: {},
    });
  });

  describe.each`
    description                               | type                            | payload
    ${'a prompt'}                             | ${DUO_CHAT_COMMAND_PROMPT_SEND} | ${{ prompt: 'Explain this' }}
    ${'a prompt for an agent by id'}          | ${DUO_CHAT_COMMAND_PROMPT_SEND} | ${{ prompt: 'Explain this', agent: { id: 'gid://gitlab/Ai::FoundationalChatAgent/chat' } }}
    ${'a prompt with additional context'}     | ${DUO_CHAT_COMMAND_PROMPT_SEND} | ${{ prompt: 'Explain this', additionalContext: [contextItem] }}
    ${'a chat start with only an agent'}      | ${DUO_CHAT_COMMAND_CHAT_START}  | ${{ agent: { name: 'Planner' } }}
    ${'a chat start with prompts and labels'} | ${DUO_CHAT_COMMAND_CHAT_START}  | ${{ agent: { name: 'Planner' }, welcomeMessage: 'Hi', predefinedPrompts: [{ text: 'One', trackingLabel: 'one' }, { text: 'Two' }], additionalContext: [contextItem] }}
    ${'a prompt with null optional fields'}   | ${DUO_CHAT_COMMAND_PROMPT_SEND} | ${{ prompt: 'Explain this', agent: null, additionalContext: null }}
    ${'a chat start with null optionals'}     | ${DUO_CHAT_COMMAND_CHAT_START}  | ${{ agent: { name: 'Planner' }, welcomeMessage: null, predefinedPrompts: [{ text: 'One', trackingLabel: null }], additionalContext: null }}
    ${'an input focus'}                       | ${DUO_CHAT_COMMAND_INPUT_FOCUS} | ${{}}
    ${'a context set'}                        | ${DUO_CHAT_COMMAND_CONTEXT_SET} | ${{ category: 'form_context', content: { scopes: ['read_api'], count: 1 } }}
    ${'a context removal'}                    | ${DUO_CHAT_COMMAND_CONTEXT_SET} | ${{ category: 'form_context', content: null }}
  `('accepts $description', ({ type, payload }) => {
    it('returns the parsed command', () => {
      const result = parseDuoChatCommand(createDuoChatCommand(type, payload));

      expect(result.success).toBe(true);
      expect(result.data).toEqual({ version: DUO_CHAT_CONTRACT_VERSION, type, payload });
    });
  });

  describe.each`
    description                               | command
    ${'an unknown type'}                      | ${createDuoChatCommand('chat.explode', {})}
    ${'an unknown version'}                   | ${{ version: 999, type: DUO_CHAT_COMMAND_INPUT_FOCUS, payload: {} }}
    ${'a missing version'}                    | ${{ type: DUO_CHAT_COMMAND_INPUT_FOCUS, payload: {} }}
    ${'an empty prompt'}                      | ${createDuoChatCommand(DUO_CHAT_COMMAND_PROMPT_SEND, { prompt: '' })}
    ${'an agent with neither id nor name'}    | ${createDuoChatCommand(DUO_CHAT_COMMAND_PROMPT_SEND, { prompt: 'Hi', agent: {} })}
    ${'a chat start without an agent'}        | ${createDuoChatCommand(DUO_CHAT_COMMAND_CHAT_START, { welcomeMessage: 'Hi' })}
    ${'context content that is not a string'} | ${createDuoChatCommand(DUO_CHAT_COMMAND_PROMPT_SEND, { prompt: 'Hi', additionalContext: [{ ...contextItem, content: {} }] })}
    ${'context set without a category'}       | ${createDuoChatCommand(DUO_CHAT_COMMAND_CONTEXT_SET, { content: {} })}
    ${'context set with a function'}          | ${createDuoChatCommand(DUO_CHAT_COMMAND_CONTEXT_SET, { category: 'form_context', content: () => {} })}
  `('rejects $description', ({ command }) => {
    it('returns an error', () => {
      expect(parseDuoChatCommand(command).success).toBe(false);
    });
  });

  it('strips unknown keys, so older chats accept newer optional fields', () => {
    const result = parseDuoChatCommand({
      ...createDuoChatCommand(DUO_CHAT_COMMAND_PROMPT_SEND, { prompt: 'Hi', fromTheFuture: 1 }),
      sentAt: 1,
    });

    expect(result.data).toEqual(
      createDuoChatCommand(DUO_CHAT_COMMAND_PROMPT_SEND, { prompt: 'Hi' }),
    );
  });
});
