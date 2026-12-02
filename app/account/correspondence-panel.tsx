"use client";

import { useCallback, useEffect, useState } from "react";
import type { FormEvent } from "react";
import {
  correspondenceStatusLabel,
  isCorrespondenceUuid,
  MAX_CORRESPONDENCE_CONTENT_LENGTH,
  parseCorrespondenceMessages,
  type CorrespondenceMessage,
  type CorrespondenceRecipient,
} from "../../lib/game/correspondence";

type Folder = "inbox" | "sent";
type ArchiveFolder = Folder | "all";

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function errorMessage(value: unknown, fallback: string) {
  return isRecord(value) && typeof value.error === "string" ? value.error : fallback;
}

function parseArchive(value: unknown, expectedCharacterId: number) {
  if (
    !isRecord(value) ||
    value.assignedCharacterId !== expectedCharacterId ||
    !Array.isArray(value.recipients)
  ) {
    throw new Error("The letter archive response is incomplete. Refresh and try again.");
  }
  const recipients = value.recipients.map((recipient): CorrespondenceRecipient => {
    if (
      !isRecord(recipient) ||
      typeof recipient.id !== "number" ||
      !Number.isSafeInteger(recipient.id) ||
      typeof recipient.displayName !== "string"
    ) {
      throw new Error("The character directory response is invalid. Refresh and try again.");
    }
    return { id: recipient.id, displayName: recipient.displayName };
  });
  return {
    messages: parseCorrespondenceMessages(value.messages, expectedCharacterId),
    recipients,
  };
}

async function fetchArchive(
  folder: ArchiveFolder,
  characterId: number,
  threadId?: string,
) {
  const query = new URLSearchParams({ folder });
  if (threadId) query.set("threadId", threadId);
  const response = await fetch(`/api/correspondence?${query.toString()}`, {
    cache: "no-store",
  });
  const result: unknown = await response.json();
  if (!response.ok) {
    throw new Error(errorMessage(result, "The letter archive could not be loaded."));
  }
  return parseArchive(result, characterId);
}

function formatDate(value: string) {
  return new Intl.DateTimeFormat("en", {
    dateStyle: "medium",
    timeStyle: "short",
    timeZone: "UTC",
  }).format(new Date(value)) + " UTC";
}

async function postAction(body: Record<string, unknown>) {
  const response = await fetch("/api/correspondence", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
    cache: "no-store",
  });
  const result: unknown = await response.json();
  if (!response.ok) {
    throw new Error(errorMessage(result, "The letter action could not be completed."));
  }
  if (!isRecord(result)) {
    throw new Error("The letter action could not be confirmed. Refresh and try again.");
  }
  return result;
}

function parseActionResult(value: Record<string, unknown>) {
  if (
    !isCorrespondenceUuid(value.messageId) ||
    !isCorrespondenceUuid(value.threadId)
  ) {
    throw new Error("The saved letter response was incomplete. Refresh and try again.");
  }
  return { messageId: value.messageId, threadId: value.threadId };
}

export default function CorrespondencePanel({
  characterId,
  characterName,
}: {
  characterId: number;
  characterName: string;
}) {
  const [folder, setFolder] = useState<Folder>("inbox");
  const [messages, setMessages] = useState<CorrespondenceMessage[]>([]);
  const [recipients, setRecipients] = useState<CorrespondenceRecipient[]>([]);
  const [selectedThreadId, setSelectedThreadId] = useState<string | null>(null);
  const [threadMessages, setThreadMessages] = useState<CorrespondenceMessage[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [isSaving, setIsSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [composerOpen, setComposerOpen] = useState(false);
  const [recipientId, setRecipientId] = useState("");
  const [content, setContent] = useState("");
  const [draftId, setDraftId] = useState<string | null>(null);
  const [draftThreadId, setDraftThreadId] = useState<string | null>(null);

  const loadFolder = useCallback(async (nextFolder: Folder) => {
    setIsLoading(true);
    setError(null);
    try {
      const archive = await fetchArchive(nextFolder, characterId);
      setMessages(archive.messages);
      setRecipients(archive.recipients);
      setFolder(nextFolder);
    } catch (loadError) {
      setMessages([]);
      setError(loadError instanceof Error ? loadError.message : "The letter archive could not be loaded.");
    } finally {
      setIsLoading(false);
    }
  }, [characterId]);

  useEffect(() => {
    let active = true;
    fetchArchive("inbox", characterId)
      .then((archive) => {
        if (!active) return;
        setMessages(archive.messages);
        setRecipients(archive.recipients);
        setFolder("inbox");
      })
      .catch((loadError: unknown) => {
        if (!active) return;
        setError(loadError instanceof Error ? loadError.message : "The letter archive could not be loaded.");
      })
      .finally(() => {
        if (active) setIsLoading(false);
      });

    return () => {
      active = false;
    };
  }, [characterId]);

  async function openConversation(threadId: string) {
    setSelectedThreadId(threadId);
    setThreadMessages([]);
    setError(null);
    setIsLoading(true);
    try {
      const archive = await fetchArchive("all", characterId, threadId);
      setThreadMessages(archive.messages.slice().reverse());

      const unreadIncoming = archive.messages.filter((message) =>
        message.recipientCharacterId === characterId &&
        message.deliveryStatus === "delivered" &&
        message.readAt === null,
      );
      for (const message of unreadIncoming) {
        await postAction({ action: "read", messageId: message.messageId });
      }
      if (unreadIncoming.length > 0) {
        const refreshed = await fetchArchive("all", characterId, threadId);
        setThreadMessages(refreshed.messages.slice().reverse());
      }
      await loadFolder(folder);
    } catch (openError) {
      setError(openError instanceof Error ? openError.message : "This conversation could not be opened.");
    } finally {
      setIsLoading(false);
    }
  }

  function startNewLetter() {
    setRecipientId("");
    setContent("");
    setDraftId(null);
    setDraftThreadId(null);
    setSelectedThreadId(null);
    setThreadMessages([]);
    setComposerOpen(true);
    setError(null);
    setNotice(null);
  }

  function startReply() {
    const latestMessage = threadMessages.slice().reverse().find(
      (message) => message.deliveryStatus !== "drafted",
    );
    if (!latestMessage || !selectedThreadId) return;
    const correspondentId = latestMessage.senderCharacterId === characterId
      ? latestMessage.recipientCharacterId
      : latestMessage.senderCharacterId;
    setRecipientId(String(correspondentId));
    setContent("");
    setDraftId(null);
    setDraftThreadId(selectedThreadId);
    setComposerOpen(true);
    setError(null);
    setNotice(null);
  }

  function resumeDraft(message: CorrespondenceMessage) {
    setRecipientId(String(message.recipientCharacterId));
    setContent(message.content ?? "");
    setDraftId(message.messageId);
    setDraftThreadId(message.threadId);
    setComposerOpen(true);
    setError(null);
    setNotice(null);
  }

  async function saveDraft(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (isSaving || draftId) return;
    setIsSaving(true);
    setError(null);
    setNotice(null);
    try {
      const result = await postAction({
        action: "draft",
        recipientCharacterId: Number(recipientId),
        content,
        ...(draftThreadId ? { threadId: draftThreadId } : {}),
      });
      const saved = parseActionResult(result);
      setDraftId(saved.messageId);
      setDraftThreadId(saved.threadId);
      setNotice("Draft saved. Its contents remain private to the participants.");
      await loadFolder("sent");
    } catch (saveError) {
      setError(saveError instanceof Error ? saveError.message : "The draft could not be saved.");
    } finally {
      setIsSaving(false);
    }
  }

  async function dispatchLetter() {
    if (isSaving) return;
    setIsSaving(true);
    setError(null);
    setNotice(null);
    try {
      let messageId = draftId;
      if (!messageId) {
        const result = await postAction({
          action: "draft",
          recipientCharacterId: Number(recipientId),
          content,
          ...(draftThreadId ? { threadId: draftThreadId } : {}),
        });
        const saved = parseActionResult(result);
        messageId = saved.messageId;
        setDraftId(saved.messageId);
        setDraftThreadId(saved.threadId);
      }
      await postAction({ action: "dispatch", messageId });
      setNotice("The letter was dispatched. Delivery will be recorded only after the shared-turn journey.");
      setComposerOpen(false);
      setContent("");
      setDraftId(null);
      setDraftThreadId(null);
      setSelectedThreadId(null);
      setThreadMessages([]);
      await loadFolder("sent");
    } catch (dispatchError) {
      setError(dispatchError instanceof Error ? dispatchError.message : "The letter could not be dispatched.");
    } finally {
      setIsSaving(false);
    }
  }

  const letterRows = messages;

  return (
    <section id="letters" className="correspondence-panel" aria-labelledby="correspondence-heading">
      <header className="correspondence-heading">
        <div>
          <p className="eyebrow"><span />PRIVATE CORRESPONDENCE</p>
          <h2 id="correspondence-heading">Letters.</h2>
          <p>Written as {characterName}. Only the sender and recipient may read a letter.</p>
        </div>
        <button className="button-outline correspondence-compose-toggle" type="button" onClick={startNewLetter}>
          Write a letter <span aria-hidden="true">↗</span>
        </button>
      </header>

      <p className="correspondence-delivery-note">
        Dispatch is recorded when you send. At the next completed world turn, the letter enters transit;
        it is delivered at the following completed turn if the recipient remains available.
        No messenger routes or travel times are modeled.
      </p>

      {error && <p className="world-turn-error" role="alert">{error}</p>}
      {notice && <p className="world-turn-success" role="status">{notice}</p>}

      {composerOpen && (
        <form className="correspondence-compose" onSubmit={saveDraft}>
          <div className="correspondence-compose-heading">
            <h3>{draftThreadId ? "Reply to the conversation" : "Write a letter"}</h3>
            <button type="button" className="correspondence-text-button" onClick={() => setComposerOpen(false)}>
              Close
            </button>
          </div>
          {draftId && (
            <p className="correspondence-draft-note">
              This saved draft is preserved as written. Dispatch it or begin a new letter to change the wording.
            </p>
          )}
          <label htmlFor="correspondence-recipient">To</label>
          <select
            id="correspondence-recipient"
            value={recipientId}
            onChange={(event) => setRecipientId(event.currentTarget.value)}
            disabled={Boolean(draftThreadId || draftId)}
            required
          >
            <option value="">Choose a character</option>
            {recipients.map((recipient) => (
              <option key={recipient.id} value={recipient.id}>{recipient.displayName}</option>
            ))}
          </select>
          <label htmlFor="correspondence-content">Letter</label>
          <textarea
            id="correspondence-content"
            value={content}
            onChange={(event) => setContent(event.currentTarget.value)}
            maxLength={MAX_CORRESPONDENCE_CONTENT_LENGTH}
            disabled={Boolean(draftId)}
            required
          />
          <div className="correspondence-compose-actions">
            <span>{content.length}/{MAX_CORRESPONDENCE_CONTENT_LENGTH}</span>
            <button className="button-outline" type="submit" disabled={isSaving || Boolean(draftId) || !recipientId || !content.trim()}>
              {isSaving ? "Saving…" : "Save draft"}
            </button>
            <button
              className="button-primary"
              type="button"
              onClick={() => void dispatchLetter()}
              disabled={isSaving || !recipientId || !content.trim()}
            >
              {isSaving ? "Sending…" : "Dispatch letter"}
            </button>
          </div>
        </form>
      )}

      <div className="correspondence-archive">
        <nav className="correspondence-folders" aria-label="Letter folders">
          <button
            type="button"
            className={folder === "inbox" ? "is-current" : ""}
            aria-pressed={folder === "inbox"}
            onClick={() => void loadFolder("inbox")}
          >
            Received
          </button>
          <button
            type="button"
            className={folder === "sent" ? "is-current" : ""}
            aria-pressed={folder === "sent"}
            onClick={() => void loadFolder("sent")}
          >
            Sent
          </button>
        </nav>

        {isLoading && <p className="correspondence-empty">Opening the archive…</p>}
        {!isLoading && !error && letterRows.length === 0 && (
          <p className="correspondence-empty">
            {folder === "inbox" ? "No letters have been received." : "No letters have been sent."}
          </p>
        )}
        {!isLoading && letterRows.length > 0 && (
          <ul className="correspondence-list">
            {letterRows.map((message) => {
              const otherName = message.senderCharacterId === characterId
                ? message.recipientName
                : message.senderName;
              const status = correspondenceStatusLabel(message.deliveryStatus, message.readAt);
              return (
                <li key={message.messageId}>
                  <button
                    type="button"
                    className={`correspondence-list-entry${selectedThreadId === message.threadId ? " is-selected" : ""}`}
                    onClick={() => void openConversation(message.threadId)}
                    aria-label={`Open conversation with ${otherName}, ${status}`}
                  >
                    <span className="correspondence-list-main">
                      <strong>{message.senderCharacterId === characterId ? `To ${otherName}` : `From ${otherName}`}</strong>
                      <small>{message.content ?? "The contents will be available when delivered."}</small>
                    </span>
                    <span className="correspondence-list-meta">
                      <strong>{status}</strong>
                      <small>{formatDate(message.createdAt)}</small>
                    </span>
                  </button>
                  {message.failureReason && <small className="correspondence-failure">{message.failureReason}</small>}
                </li>
              );
            })}
          </ul>
        )}
      </div>

      {selectedThreadId && (
        <section className="correspondence-thread" aria-labelledby="correspondence-thread-heading">
          <header>
            <h3 id="correspondence-thread-heading">Conversation</h3>
            <div className="correspondence-thread-actions">
              {threadMessages.some((message) =>
                message.senderCharacterId === characterId &&
                message.deliveryStatus === "drafted",
              ) && (
                <button
                  type="button"
                  className="correspondence-text-button"
                  onClick={() => {
                    const draft = threadMessages.find((message) =>
                      message.senderCharacterId === characterId &&
                      message.deliveryStatus === "drafted",
                    );
                    if (draft) resumeDraft(draft);
                  }}
                >
                  Review saved draft
                </button>
              )}
              {threadMessages.some((message) => message.deliveryStatus !== "drafted") && (
              <button type="button" className="correspondence-text-button" onClick={startReply}>
                Reply
              </button>
              )}
            </div>
          </header>
          {threadMessages.length === 0 && !isLoading ? (
            <p className="correspondence-empty">No letters in this conversation are available.</p>
          ) : (
            <ol>
              {threadMessages.map((message) => (
                <li key={message.messageId}>
                  <div className="correspondence-thread-meta">
                    <strong>{message.senderName} to {message.recipientName}</strong>
                    <span>{correspondenceStatusLabel(message.deliveryStatus, message.readAt)}</span>
                  </div>
                  <small>
                    World Turn {message.draftedTurn} · {formatDate(message.createdAt)}
                  </small>
                  <p>{message.content ?? "The letter's contents remain unavailable until delivery."}</p>
                  {message.failureReason && <p className="correspondence-failure">{message.failureReason}</p>}
                </li>
              ))}
            </ol>
          )}
        </section>
      )}
    </section>
  );
}
