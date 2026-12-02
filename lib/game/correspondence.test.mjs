import assert from "node:assert/strict";
import test from "node:test";
import {
  correspondenceStatusLabel,
  parseCorrespondenceAction,
  parseCorrespondenceMessages,
} from "./correspondence.ts";

const messageId = "11111111-1111-4111-8111-111111111111";
const threadId = "22222222-2222-4222-8222-222222222222";

test("accepts only draft, dispatch, and read requests without client-supplied identity", () => {
  assert.deepEqual(
    parseCorrespondenceAction({
      action: "draft",
      recipientCharacterId: 8,
      content: "A private letter.",
    }),
    {
      action: "draft",
      recipientCharacterId: 8,
      content: "A private letter.",
    },
  );
  assert.deepEqual(
    parseCorrespondenceAction({ action: "dispatch", messageId }),
    { action: "dispatch", messageId },
  );
  assert.deepEqual(
    parseCorrespondenceAction({ action: "read", messageId }),
    { action: "read", messageId },
  );
  assert.throws(
    () => parseCorrespondenceAction({
      action: "draft",
      senderCharacterId: 99,
      recipientCharacterId: 8,
      content: "Impersonation attempt.",
    }),
    /playable recipient/,
  );
  assert.throws(
    () => parseCorrespondenceAction({ action: "read", messageId, characterId: 99 }),
    /valid letter identifier/,
  );
});

test("validates recipients, content limits, threads, and message identifiers", () => {
  assert.throws(
    () => parseCorrespondenceAction({ action: "draft", recipientCharacterId: 0, content: "A letter." }),
    /playable recipient/,
  );
  assert.throws(
    () => parseCorrespondenceAction({
      action: "draft",
      recipientCharacterId: 8,
      content: " ",
    }),
    /playable recipient/,
  );
  assert.throws(
    () => parseCorrespondenceAction({
      action: "draft",
      recipientCharacterId: 8,
      content: "a".repeat(6001),
    }),
    /playable recipient/,
  );
  assert.throws(
    () => parseCorrespondenceAction({
      action: "draft",
      recipientCharacterId: 8,
      content: "A letter.",
      threadId: "not-a-uuid",
    }),
    /playable recipient/,
  );
  assert.throws(
    () => parseCorrespondenceAction({ action: "dispatch", messageId: "1" }),
    /valid letter identifier/,
  );
  assert.equal(
    parseCorrespondenceAction({
      action: "draft",
      recipientCharacterId: 8,
      content: "A reply.",
      threadId,
    }).threadId,
    threadId,
  );
});

test("keeps unavailable incoming contents masked and rejects inconsistent read states", () => {
  const pending = {
    message_id: messageId,
    thread_id: threadId,
    sender_character_id: 4,
    sender_name: "Sender",
    recipient_character_id: 8,
    recipient_name: "Recipient",
    content: null,
    delivery_status: "in_transit",
    drafted_turn: 1,
    created_at: "2025-01-01T00:00:00.000Z",
    dispatched_turn: 1,
    dispatched_at: "2025-01-01T00:00:00.000Z",
    in_transit_turn: 1,
    in_transit_at: "2025-01-08T00:00:00.000Z",
    delivered_turn: null,
    delivered_at: null,
    failed_turn: null,
    failed_at: null,
    failure_reason: null,
    read_at: null,
  };
  assert.equal(parseCorrespondenceMessages([pending], 8)[0].content, null);
  assert.throws(
    () => parseCorrespondenceMessages([{ ...pending, content: "Undelivered secret." }], 8),
    /outside the character's visibility/,
  );
  assert.equal(correspondenceStatusLabel("delivered", "2025-01-09T00:00:00.000Z"), "Read");
  assert.equal(correspondenceStatusLabel("in_transit", null), "In transit");
  assert.throws(
    () => parseCorrespondenceMessages(
      [{ ...pending, read_at: "2025-01-09T00:00:00.000Z" }],
      8,
    ),
    /invalid record/,
  );
});
