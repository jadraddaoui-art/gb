import { createDuoChatChannel } from 'ee/ai/duo_agentic_chat/contract/channel';
import {
  createDuoChatCommand,
  DUO_CHAT_COMMAND_CONTEXT_SET,
  DUO_CHAT_COMMAND_INPUT_FOCUS,
  DUO_CHAT_COMMAND_PROMPT_SEND,
} from 'ee/ai/duo_agentic_chat/contract/commands';
import {
  createDuoChatEvent,
  DUO_CHAT_EVENT_HISTORY_SHOW,
  DUO_CHAT_EVENT_SESSION_SHOW,
} from 'ee/ai/duo_agentic_chat/contract/events';

const promptCommand = (prompt) => createDuoChatCommand(DUO_CHAT_COMMAND_PROMPT_SEND, { prompt });
const contextCommand = (category, content) =>
  createDuoChatCommand(DUO_CHAT_COMMAND_CONTEXT_SET, { category, content });
const focusCommand = createDuoChatCommand(DUO_CHAT_COMMAND_INPUT_FOCUS);
const sessionEvent = createDuoChatEvent(DUO_CHAT_EVENT_SESSION_SHOW, { id: 1 });

describe('createDuoChatChannel', () => {
  let channel;
  let onError;

  beforeEach(() => {
    onError = jest.fn();
    channel = createDuoChatChannel({ onError });
  });

  it('requires an onError function', () => {
    expect(() => createDuoChatChannel()).toThrow(
      'createDuoChatChannel requires an `onError` function',
    );
  });

  describe('commands', () => {
    it('delivers a command to the subscribed handler', () => {
      const handler = jest.fn();
      channel.onCommand(handler);

      expect(channel.dispatch(focusCommand)).toBe(true);
      expect(handler).toHaveBeenCalledWith(focusCommand);
    });

    it('buffers commands until a handler subscribes, then delivers them in order', () => {
      channel.dispatch(promptCommand('first'));
      channel.dispatch(promptCommand('second'));

      const handler = jest.fn();
      channel.onCommand(handler);

      expect(handler.mock.calls).toEqual([[promptCommand('first')], [promptCommand('second')]]);
    });

    it('keeps dispatch order when a handler dispatches while the buffer is flushed', () => {
      channel.dispatch(promptCommand('first'));
      channel.dispatch(promptCommand('second'));
      const handler = jest.fn((command) => {
        if (command.payload.prompt === 'first') channel.dispatch(promptCommand('third'));
      });

      channel.onCommand(handler);

      expect(handler.mock.calls.map(([command]) => command.payload.prompt)).toEqual([
        'first',
        'second',
        'third',
      ]);
    });

    it('finishes delivering a command before delivering one its handler dispatches', () => {
      const delivered = [];
      channel.onCommand((command) => {
        delivered.push(`start ${command.payload.prompt}`);
        if (command.payload.prompt === 'first') channel.dispatch(promptCommand('second'));
        delivered.push(`end ${command.payload.prompt}`);
      });

      channel.dispatch(promptCommand('first'));

      expect(delivered).toEqual(['start first', 'end first', 'start second', 'end second']);
    });

    it('hands the rest of the buffer to a handler that replaces the current one mid-flush', () => {
      const replacement = jest.fn();
      const first = jest.fn(() => channel.onCommand(replacement));
      channel.dispatch(promptCommand('first'));
      channel.dispatch(promptCommand('second'));

      channel.onCommand(first);

      expect(first.mock.calls).toEqual([[promptCommand('first')]]);
      expect(replacement.mock.calls).toEqual([[promptCommand('second')]]);
    });

    it('sends commands to the latest handler only', () => {
      const oldHandler = jest.fn();
      const newHandler = jest.fn();
      const disposeOld = channel.onCommand(oldHandler);
      channel.onCommand(newHandler);

      disposeOld();
      channel.dispatch(focusCommand);

      expect(oldHandler).not.toHaveBeenCalled();
      expect(newHandler).toHaveBeenCalledWith(focusCommand);
    });

    it('keeps a resubscribed handler when an older subscription of it is disposed', () => {
      const handler = jest.fn();
      const disposeFirst = channel.onCommand(handler);
      channel.onCommand(handler);

      disposeFirst();
      channel.dispatch(focusCommand);

      expect(handler).toHaveBeenCalledWith(focusCommand);
    });

    it('buffers again once the handler is disposed', () => {
      const handler = jest.fn();
      const dispose = channel.onCommand(handler);

      dispose();
      channel.dispatch(focusCommand);

      expect(handler).not.toHaveBeenCalled();

      const nextHandler = jest.fn();
      channel.onCommand(nextHandler);

      expect(nextHandler).toHaveBeenCalledWith(focusCommand);
    });

    it('drops an invalid command and reports it', () => {
      const handler = jest.fn();
      channel.onCommand(handler);
      const invalid = promptCommand('');

      expect(channel.dispatch(invalid)).toBe(false);
      expect(handler).not.toHaveBeenCalled();
      expect(onError).toHaveBeenCalledWith(expect.any(Error), {
        kind: 'invalid-command',
        message: invalid,
      });
    });

    it('reports a throwing handler, keeps delivering, and does not throw at the dispatcher', () => {
      const error = new Error('handler failed');
      const handler = jest.fn((command) => {
        if (command.payload.prompt === 'first') throw error;
      });
      channel.dispatch(promptCommand('first'));
      channel.dispatch(promptCommand('second'));

      channel.onCommand(handler);

      expect(handler).toHaveBeenCalledTimes(2);
      expect(onError).toHaveBeenCalledWith(error, {
        kind: 'command-handler',
        message: promptCommand('first'),
      });
    });
  });

  describe('context', () => {
    it('delivers context.set to the current handler', () => {
      const handler = jest.fn();
      channel.onCommand(handler);

      channel.dispatch(contextCommand('form_context', { a: 1 }));

      expect(handler).toHaveBeenCalledWith(contextCommand('form_context', { a: 1 }));
    });

    it('gives a new handler only the latest value of each category, before other commands', () => {
      channel.dispatch(contextCommand('form_context', { a: 1 }));
      channel.dispatch(focusCommand);
      channel.dispatch(contextCommand('form_context', { a: 2 }));
      channel.dispatch(contextCommand('dashboard_context', { b: 1 }));

      const handler = jest.fn();
      channel.onCommand(handler);

      expect(handler.mock.calls).toEqual([
        [contextCommand('form_context', { a: 2 })],
        [contextCommand('dashboard_context', { b: 1 })],
        [focusCommand],
      ]);
    });

    it('replays the context to a handler that replaces the previous one, as on a remount', () => {
      channel.onCommand(jest.fn());
      channel.dispatch(contextCommand('form_context', { a: 1 }));

      const remounted = jest.fn();
      channel.onCommand(remounted);

      expect(remounted.mock.calls).toEqual([[contextCommand('form_context', { a: 1 })]]);
    });

    it('does not replay a category that was removed', () => {
      channel.onCommand(jest.fn());
      channel.dispatch(contextCommand('form_context', { a: 1 }));
      channel.dispatch(contextCommand('form_context', null));

      const remounted = jest.fn();
      channel.onCommand(remounted);

      expect(remounted).not.toHaveBeenCalled();
    });
  });

  describe('events', () => {
    it('delivers an event to every subscriber of its type', () => {
      const first = jest.fn();
      const second = jest.fn();
      const otherType = jest.fn();
      channel.on(DUO_CHAT_EVENT_SESSION_SHOW, first);
      channel.on(DUO_CHAT_EVENT_SESSION_SHOW, second);
      channel.on(DUO_CHAT_EVENT_HISTORY_SHOW, otherType);

      expect(channel.emit(sessionEvent)).toBe(true);
      expect(first).toHaveBeenCalledWith(sessionEvent);
      expect(second).toHaveBeenCalledWith(sessionEvent);
      expect(otherType).not.toHaveBeenCalled();
    });

    it('does not buffer events emitted before anyone subscribes', () => {
      channel.emit(sessionEvent);
      const handler = jest.fn();
      channel.on(DUO_CHAT_EVENT_SESSION_SHOW, handler);

      expect(handler).not.toHaveBeenCalled();
    });

    it('does not deliver an event to a subscriber added while it is being emitted', () => {
      const late = jest.fn();
      channel.on(DUO_CHAT_EVENT_SESSION_SHOW, () => channel.on(DUO_CHAT_EVENT_SESSION_SHOW, late));

      channel.emit(sessionEvent);

      expect(late).not.toHaveBeenCalled();
    });

    it('stops delivering to a disposed subscriber', () => {
      const handler = jest.fn();
      const dispose = channel.on(DUO_CHAT_EVENT_SESSION_SHOW, handler);

      dispose();
      channel.emit(sessionEvent);

      expect(handler).not.toHaveBeenCalled();
    });

    it('disposes only its own subscription when a handler is subscribed twice', () => {
      const handler = jest.fn();
      const disposeFirst = channel.on(DUO_CHAT_EVENT_SESSION_SHOW, handler);
      channel.on(DUO_CHAT_EVENT_SESSION_SHOW, handler);

      disposeFirst();
      channel.emit(sessionEvent);

      expect(handler).toHaveBeenCalledTimes(1);
    });

    it('drops an invalid event and reports it', () => {
      const handler = jest.fn();
      channel.on(DUO_CHAT_EVENT_SESSION_SHOW, handler);
      const invalid = createDuoChatEvent(DUO_CHAT_EVENT_SESSION_SHOW, {});

      expect(channel.emit(invalid)).toBe(false);
      expect(handler).not.toHaveBeenCalled();
      expect(onError).toHaveBeenCalledWith(expect.any(Error), {
        kind: 'invalid-event',
        message: invalid,
      });
    });

    it('keeps delivering to other subscribers when one throws', () => {
      const error = new Error('subscriber failed');
      const next = jest.fn();
      channel.on(DUO_CHAT_EVENT_SESSION_SHOW, () => {
        throw error;
      });
      channel.on(DUO_CHAT_EVENT_SESSION_SHOW, next);

      channel.emit(sessionEvent);

      expect(next).toHaveBeenCalledWith(sessionEvent);
      expect(onError).toHaveBeenCalledWith(error, {
        kind: 'event-handler',
        message: sessionEvent,
      });
    });

    it('throws when subscribing to an unknown event type', () => {
      expect(() => channel.on('chat.exploded', jest.fn())).toThrow(
        'Unknown Duo Chat event type: chat.exploded',
      );
    });
  });
});
