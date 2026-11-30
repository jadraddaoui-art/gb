import { z } from 'zod';
import { DUO_CHAT_CONTRACT_VERSION } from './version';

export const DUO_CHAT_COMMAND_PROMPT_SEND = 'prompt.send';
export const DUO_CHAT_COMMAND_CHAT_START = 'chat.start';
export const DUO_CHAT_COMMAND_INPUT_FOCUS = 'input.focus';
export const DUO_CHAT_COMMAND_CONTEXT_SET = 'context.set';

const agentSchema = z
  .object({
    id: z.string().min(1).optional(),
    name: z.string().min(1).optional(),
  })
  .refine(({ id, name }) => Boolean(id || name));

// Sent to the Duo Workflow Service as is, which is why content and metadata are strings.
const contextItemSchema = z.object({
  category: z.string().min(1),
  content: z.string(),
  metadata: z.string(),
});

const predefinedPromptSchema = z.object({
  text: z.string().min(1),
  trackingLabel: z.string().min(1).nullish(),
});

// Optional fields accept null as well as undefined: the existing integration APIs default
// them to null.
const commandSchema = (type, payload) =>
  z.object({
    version: z.literal(DUO_CHAT_CONTRACT_VERSION),
    type: z.literal(type),
    payload,
  });

export const duoChatCommandSchema = z.discriminatedUnion('type', [
  commandSchema(
    DUO_CHAT_COMMAND_PROMPT_SEND,
    z.object({
      prompt: z.string().min(1),
      agent: agentSchema.nullish(),
      additionalContext: z.array(contextItemSchema).nullish(),
    }),
  ),
  commandSchema(
    DUO_CHAT_COMMAND_CHAT_START,
    z.object({
      agent: agentSchema,
      welcomeMessage: z.string().min(1).nullish(),
      predefinedPrompts: z.array(predefinedPromptSchema).nullish(),
      additionalContext: z.array(contextItemSchema).nullish(),
    }),
  ),
  commandSchema(DUO_CHAT_COMMAND_INPUT_FOCUS, z.object({})),
  commandSchema(
    DUO_CHAT_COMMAND_CONTEXT_SET,
    z.object({
      category: z.string().min(1),
      // null removes the category's context.
      content: z.json().nullable(),
    }),
  ),
]);

export const DUO_CHAT_COMMAND_TYPES = duoChatCommandSchema.options.map(
  (option) => option.shape.type.value,
);

export const createDuoChatCommand = (type, payload = {}) => ({
  version: DUO_CHAT_CONTRACT_VERSION,
  type,
  payload,
});

// Unknown keys are stripped rather than rejected, so an older chat accepts commands that
// carry newer optional fields.
export const parseDuoChatCommand = (command) => duoChatCommandSchema.safeParse(command);
