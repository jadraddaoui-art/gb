import { z } from 'zod';
import { DUO_CHAT_CONTRACT_VERSION } from './version';

export const DUO_CHAT_EVENT_TOOL_REQUESTED = 'tool.requested';
export const DUO_CHAT_EVENT_TOOL_COMPLETED = 'tool.completed';
export const DUO_CHAT_EVENT_TOOL_FAILED = 'tool.failed';
export const DUO_CHAT_EVENT_SESSION_SHOW = 'session.show';
export const DUO_CHAT_EVENT_HISTORY_SHOW = 'history.show';
export const DUO_CHAT_EVENT_HEADER_TITLE_CHANGED = 'header.title-changed';
export const DUO_CHAT_EVENT_HEADER_SUBTITLE_CHANGED = 'header.subtitle-changed';

const idSchema = z.union([z.string().min(1), z.number().int().positive()]);

const eventSchema = (type, payload) =>
  z.object({
    version: z.literal(DUO_CHAT_CONTRACT_VERSION),
    type: z.literal(type),
    payload,
  });

export const duoChatEventSchema = z.discriminatedUnion('type', [
  eventSchema(DUO_CHAT_EVENT_TOOL_REQUESTED, z.object({ messageId: idSchema, name: z.string() })),
  eventSchema(
    DUO_CHAT_EVENT_TOOL_COMPLETED,
    z.object({ messageId: idSchema, name: z.string(), args: z.json().optional() }),
  ),
  eventSchema(
    DUO_CHAT_EVENT_TOOL_FAILED,
    z.object({ messageId: idSchema, name: z.string(), content: z.json().optional() }),
  ),
  eventSchema(DUO_CHAT_EVENT_SESSION_SHOW, z.object({ id: idSchema })),
  eventSchema(DUO_CHAT_EVENT_HISTORY_SHOW, z.object({})),
  eventSchema(DUO_CHAT_EVENT_HEADER_TITLE_CHANGED, z.object({ title: z.string().nullable() })),
  eventSchema(DUO_CHAT_EVENT_HEADER_SUBTITLE_CHANGED, z.object({ subtitle: z.string() })),
]);

export const DUO_CHAT_EVENT_TYPES = duoChatEventSchema.options.map(
  (option) => option.shape.type.value,
);

export const createDuoChatEvent = (type, payload = {}) => ({
  version: DUO_CHAT_CONTRACT_VERSION,
  type,
  payload,
});

export const parseDuoChatEvent = (event) => duoChatEventSchema.safeParse(event);
