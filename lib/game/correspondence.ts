export const MAX_CORRESPONDENCE_CONTENT_LENGTH = 6000;

const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export type CorrespondenceDeliveryStatus =
  | "drafted"
  | "dispatched"
  | "in_transit"
  | "delivered"
  | "failed";

export type CorrespondenceMessage = {
  messageId: string;
  threadId: string;
  senderCharacterId: number;
  senderName: string;
  recipientCharacterId: number;
  recipientName: string;
  content: string | null;
  deliveryStatus: CorrespondenceDeliveryStatus;
  draftedTurn: number;
  createdAt: string;
  dispatchedTurn: number | null;
  dispatchedAt: string | null;
  inTransitTurn: number | null;
  inTransitAt: string | null;
  deliveredTurn: number | null;
  deliveredAt: string | null;
  failedTurn: number | null;
  failedAt: string | null;
  failureReason: string | null;
  readAt: string | null;
};

export type CorrespondenceRecipient = {
  id: number;
  displayName: string;
};

export type CorrespondenceAction =
  | {
      action: "draft";
      recipientCharacterId: number;
      content: string;
      threadId?: string;
    }
  | { action: "dispatch"; messageId: string }
  | { action: "read"; messageId: string };

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function hasExactKeys(value: Record<string, unknown>, keys: string[]) {
  return Object.keys(value).length === keys.length &&
    keys.every((key) => Object.prototype.hasOwnProperty.call(value, key));
}

export function isCorrespondenceUuid(value: unknown): value is string {
  return typeof value === "string" && UUID_PATTERN.test(value);
}

export function parseCorrespondenceAction(value: unknown): CorrespondenceAction {
  if (!isRecord(value) || typeof value.action !== "string") {
    throw new TypeError("Choose a valid letter action.");
  }

  if (value.action === "draft") {
    const allowedKeys = value.threadId === undefined
      ? ["action", "recipientCharacterId", "content"]
      : ["action", "recipientCharacterId", "content", "threadId"];
    if (
      !hasExactKeys(value, allowedKeys) ||
      typeof value.recipientCharacterId !== "number" ||
      !Number.isSafeInteger(value.recipientCharacterId) ||
      value.recipientCharacterId < 1 ||
      typeof value.content !== "string" ||
      value.content.trim().length === 0 ||
      value.content.length > MAX_CORRESPONDENCE_CONTENT_LENGTH ||
      (value.threadId !== undefined && !isCorrespondenceUuid(value.threadId))
    ) {
      throw new TypeError("Provide a playable recipient and a letter of 1-6000 characters.");
    }
    return {
      action: "draft",
      recipientCharacterId: value.recipientCharacterId,
      content: value.content,
      ...(typeof value.threadId === "string" ? { threadId: value.threadId } : {}),
    };
  }

  if (value.action === "dispatch" || value.action === "read") {
    if (!hasExactKeys(value, ["action", "messageId"]) || !isCorrespondenceUuid(value.messageId)) {
      throw new TypeError("Provide a valid letter identifier.");
    }
    return { action: value.action, messageId: value.messageId };
  }

  throw new TypeError("Choose a valid letter action.");
}

function isNullableString(value: unknown): value is string | null {
  return value === null || typeof value === "string";
}

function isNullableTurn(value: unknown): value is number | null {
  return value === null || (typeof value === "number" && Number.isSafeInteger(value) && value > 0);
}

function isTimestamp(value: unknown): value is string {
  return typeof value === "string" && !Number.isNaN(Date.parse(value));
}

function isNullableTimestamp(value: unknown): value is string | null {
  return value === null || isTimestamp(value);
}

const DELIVERY_STATUSES: CorrespondenceDeliveryStatus[] = [
  "drafted",
  "dispatched",
  "in_transit",
  "delivered",
  "failed",
];

export function parseCorrespondenceMessages(
  value: unknown,
  viewerCharacterId: number,
): CorrespondenceMessage[] {
  if (!Array.isArray(value)) {
    throw new TypeError("The letter archive response is invalid.");
  }

  return value.map((row): CorrespondenceMessage => {
    if (
      !isRecord(row) ||
      !isCorrespondenceUuid(row.message_id) ||
      !isCorrespondenceUuid(row.thread_id) ||
      typeof row.sender_character_id !== "number" ||
      !Number.isSafeInteger(row.sender_character_id) ||
      typeof row.sender_name !== "string" ||
      typeof row.recipient_character_id !== "number" ||
      !Number.isSafeInteger(row.recipient_character_id) ||
      typeof row.recipient_name !== "string" ||
      !isNullableString(row.content) ||
      typeof row.delivery_status !== "string" ||
      !DELIVERY_STATUSES.includes(row.delivery_status as CorrespondenceDeliveryStatus) ||
      !isNullableTurn(row.drafted_turn) ||
      row.drafted_turn === null ||
      !isTimestamp(row.created_at) ||
      !isNullableTurn(row.dispatched_turn) ||
      !isNullableTimestamp(row.dispatched_at) ||
      !isNullableTurn(row.in_transit_turn) ||
      !isNullableTimestamp(row.in_transit_at) ||
      !isNullableTurn(row.delivered_turn) ||
      !isNullableTimestamp(row.delivered_at) ||
      !isNullableTurn(row.failed_turn) ||
      !isNullableTimestamp(row.failed_at) ||
      !isNullableString(row.failure_reason) ||
      !isNullableTimestamp(row.read_at) ||
      (row.read_at !== null && row.delivery_status !== "delivered")
    ) {
      throw new TypeError("The letter archive contains an invalid record.");
    }

    const viewerIsSender = row.sender_character_id === viewerCharacterId;
    const viewerIsRecipient = row.recipient_character_id === viewerCharacterId;
    if (
      (!viewerIsSender && !viewerIsRecipient) ||
      (viewerIsSender && row.content === null) ||
      (viewerIsRecipient && (
        row.delivery_status === "drafted" ||
        (row.delivery_status === "delivered") !== (row.content !== null)
      ))
    ) {
      throw new TypeError("The letter archive contains a record outside the character's visibility.");
    }

    return {
      messageId: row.message_id,
      threadId: row.thread_id,
      senderCharacterId: row.sender_character_id,
      senderName: row.sender_name,
      recipientCharacterId: row.recipient_character_id,
      recipientName: row.recipient_name,
      content: row.content,
      deliveryStatus: row.delivery_status as CorrespondenceDeliveryStatus,
      draftedTurn: row.drafted_turn,
      createdAt: row.created_at,
      dispatchedTurn: row.dispatched_turn,
      dispatchedAt: row.dispatched_at,
      inTransitTurn: row.in_transit_turn,
      inTransitAt: row.in_transit_at,
      deliveredTurn: row.delivered_turn,
      deliveredAt: row.delivered_at,
      failedTurn: row.failed_turn,
      failedAt: row.failed_at,
      failureReason: row.failure_reason,
      readAt: row.read_at,
    };
  });
}

export function correspondenceStatusLabel(
  status: CorrespondenceDeliveryStatus,
  readAt: string | null,
) {
  if (status === "delivered" && readAt) return "Read";
  switch (status) {
    case "drafted":
      return "Draft";
    case "dispatched":
      return "Dispatched";
    case "in_transit":
      return "In transit";
    case "delivered":
      return "Delivered";
    case "failed":
      return "Failed";
  }
}
