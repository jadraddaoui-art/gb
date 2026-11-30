import {
  createDuoChatCommand,
  parseDuoChatCommand,
  DUO_CHAT_COMMAND_CONTEXT_SET,
} from './commands';
import { DUO_CHAT_EVENT_TYPES, parseDuoChatEvent } from './events';

/**
 * The one connection between Duo Chat and its host: commands go in, events come out.
 *
 * Commands have a single consumer, the mounted chat, and are delivered in the order they
 * were dispatched. Commands dispatched before it subscribes are buffered. When two chat
 * instances overlap (a remount), the latest subscriber wins and the old one's disposer
 * is a no-op. `context.set` is state: each new subscriber first gets the latest value
 * of every category.
 *
 * Events fan out to every subscriber and are not buffered.
 *
 * Invalid messages and throwing handlers are passed to `onError` and never reach the
 * caller, so a bad command from one feature cannot break the page.
 *
 * @param {Object} options
 * @param {Function} options.onError - Called with `(error, { kind, message })`.
 */
export const createDuoChatChannel = ({ onError } = {}) => {
  if (typeof onError !== 'function') {
    throw new Error('createDuoChatChannel requires an `onError` function');
  }

  const pendingCommands = [];
  const eventSubscriptions = new Map(DUO_CHAT_EVENT_TYPES.map((type) => [type, new Set()]));
  const contextByCategory = new Map();
  let commandSubscription = null;
  let isFlushing = false;

  // Not re-entrant: a command dispatched from inside a handler is queued behind the ones
  // already waiting, so delivery order always matches dispatch order.
  const flushCommands = () => {
    if (isFlushing) return;
    isFlushing = true;

    try {
      while (pendingCommands.length && commandSubscription) {
        const command = pendingCommands.shift();

        try {
          commandSubscription.handler(command);
        } catch (error) {
          onError(error, { kind: 'command-handler', message: command });
        }
      }
    } finally {
      isFlushing = false;
    }
  };

  return {
    dispatch(command) {
      const result = parseDuoChatCommand(command);

      if (!result.success) {
        onError(result.error, { kind: 'invalid-command', message: command });
        return false;
      }

      if (result.data.type === DUO_CHAT_COMMAND_CONTEXT_SET) {
        const { category, content } = result.data.payload;

        if (content === null) {
          contextByCategory.delete(category);
        } else {
          contextByCategory.set(category, content);
        }

        // The next subscriber gets the latest value from contextByCategory instead.
        if (!commandSubscription) return true;
      }

      pendingCommands.push(result.data);
      flushCommands();

      return true;
    },

    onCommand(handler) {
      const subscription = { handler };
      commandSubscription = subscription;

      pendingCommands.unshift(
        ...[...contextByCategory].map(([category, content]) =>
          createDuoChatCommand(DUO_CHAT_COMMAND_CONTEXT_SET, { category, content }),
        ),
      );
      flushCommands();

      return () => {
        if (commandSubscription === subscription) commandSubscription = null;
      };
    },

    emit(event) {
      const result = parseDuoChatEvent(event);

      if (!result.success) {
        onError(result.error, { kind: 'invalid-event', message: event });
        return false;
      }

      // A copy, so a subscription added while emitting does not receive this event.
      [...eventSubscriptions.get(result.data.type)].forEach(({ handler }) => {
        try {
          handler(result.data);
        } catch (error) {
          onError(error, { kind: 'event-handler', message: result.data });
        }
      });

      return true;
    },

    on(type, handler) {
      const subscriptions = eventSubscriptions.get(type);

      if (!subscriptions) {
        throw new Error(`Unknown Duo Chat event type: ${type}`);
      }

      const subscription = { handler };
      subscriptions.add(subscription);

      return () => subscriptions.delete(subscription);
    },
  };
};
