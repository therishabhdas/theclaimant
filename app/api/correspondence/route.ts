import { cookies } from "next/headers";
import { createClient } from "../../../lib/supabase/server";
import {
  isCorrespondenceUuid,
  parseCorrespondenceAction,
  parseCorrespondenceMessages,
  type CorrespondenceAction,
} from "../../../lib/game/correspondence";

const MAX_BODY_BYTES = 48_000;

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function response(
  body: unknown,
  status = 200,
) {
  return Response.json(body, {
    status,
    headers: { "Cache-Control": "no-store" },
  });
}

function isSameOrigin(request: Request) {
  const origin = request.headers.get("origin");
  const host = request.headers.get("host");
  if (origin && host) {
    try {
      return new URL(origin).host === host;
    } catch {
      return false;
    }
  }
  const fetchSite = request.headers.get("sec-fetch-site");
  return fetchSite === "same-origin" || fetchSite === "same-site";
}

async function readJsonBody(request: Request): Promise<unknown> {
  const contentLength = request.headers.get("content-length");
  if (contentLength !== null && Number(contentLength) > MAX_BODY_BYTES) {
    throw new RangeError("The letter request is too large.");
  }
  if (!request.body) throw new SyntaxError("The request body is empty.");

  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let totalBytes = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    totalBytes += value.byteLength;
    if (totalBytes > MAX_BODY_BYTES) {
      await reader.cancel();
      throw new RangeError("The letter request is too large.");
    }
    chunks.push(value);
  }

  const bytes = new Uint8Array(totalBytes);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return JSON.parse(new TextDecoder().decode(bytes)) as unknown;
}

function correspondenceErrorStatus(message: string) {
  if (message.includes("CORRESPONDENCE_NOT_ASSIGNED")) return 403;
  if (message.includes("CORRESPONDENCE_NOT_FOUND")) return 404;
  if (message.includes("CORRESPONDENCE_INVALID")) return 422;
  return 500;
}

export async function GET(request: Request) {
  if (!isSameOrigin(request)) {
    return response({ error: "The request origin could not be verified." }, 403);
  }

  try {
    const supabase = createClient(await cookies());
    const { data: { user }, error: authError } = await supabase.auth.getUser();
    if (authError || !user) {
      if (authError) console.error("Unable to authenticate correspondence access:", authError.message);
      return response({ error: "Sign in before opening correspondence." }, 401);
    }

    const url = new URL(request.url);
    const folder = url.searchParams.get("folder") ?? "inbox";
    const threadId = url.searchParams.get("threadId");
    if (
      !["inbox", "sent", "all"].includes(folder) ||
      (threadId !== null && !isCorrespondenceUuid(threadId))
    ) {
      return response({ error: "Choose a valid letter folder or conversation." }, 400);
    }

    const { data: assignment, error: assignmentError } = await supabase
      .from("user_character_assignments")
      .select("character_id")
      .eq("user_id", user.id)
      .maybeSingle();
    if (assignmentError) {
      console.error("Unable to verify correspondence character assignment:", assignmentError.message);
      return response({ error: "The assigned character could not be verified." }, 500);
    }
    if (!assignment) {
      return response({ error: "No character is assigned to this account." }, 403);
    }

    const [messageResult, recipientResult] = await Promise.all([
      supabase.rpc("list_correspondence_messages", {
        p_folder: folder,
        p_thread_id: threadId,
      }),
      supabase
        .from("playable_characters")
        .select("id, display_name")
        .eq("is_playable", true)
        .neq("id", assignment.character_id)
        .order("display_name", { ascending: true }),
    ]);

    if (messageResult.error) {
      console.error("Unable to load private correspondence:", messageResult.error.message);
      return response({ error: "The letter archive could not be loaded." }, 500);
    }
    if (recipientResult.error) {
      console.error("Unable to load correspondence recipients:", recipientResult.error.message);
      return response({ error: "The character directory could not be loaded." }, 500);
    }

    const messages = parseCorrespondenceMessages(
      messageResult.data,
      assignment.character_id,
    );
    const recipients = recipientResult.data.map((character) => ({
      id: character.id,
      displayName: character.display_name,
    }));

    return response({
      assignedCharacterId: assignment.character_id,
      messages,
      recipients,
    });
  } catch (error) {
    console.error(
      "Unable to load private correspondence:",
      error instanceof Error ? error.message : "Unknown error",
    );
    return response({ error: "The letter archive could not be loaded." }, 500);
  }
}

export async function POST(request: Request) {
  if (!isSameOrigin(request)) {
    return response({ error: "The request origin could not be verified." }, 403);
  }
  if (!request.headers.get("content-type")?.toLowerCase().includes("application/json")) {
    return response({ error: "Send the letter request as application/json." }, 415);
  }

  let body: unknown;
  try {
    body = await readJsonBody(request);
  } catch (error) {
    if (error instanceof RangeError) return response({ error: error.message }, 413);
    return response({ error: "The letter request must be valid JSON." }, 400);
  }

  let action: CorrespondenceAction;
  try {
    action = parseCorrespondenceAction(body);
  } catch (error) {
    return response({
      error: error instanceof Error ? error.message : "The letter request is invalid.",
    }, 400);
  }

  try {
    const supabase = createClient(await cookies());
    const { data: { user }, error: authError } = await supabase.auth.getUser();
    if (authError || !user) {
      if (authError) console.error("Unable to authenticate a correspondence action:", authError.message);
      return response({ error: "Sign in before sending or reading letters." }, 401);
    }

    const result = action.action === "draft"
      ? await supabase.rpc("create_correspondence_draft", {
          p_recipient_character_id: action.recipientCharacterId,
          p_content: action.content,
          p_thread_id: action.threadId ?? null,
        })
      : action.action === "dispatch"
        ? await supabase.rpc("dispatch_correspondence_message", {
            p_message_id: action.messageId,
          })
        : await supabase.rpc("mark_correspondence_message_read", {
            p_message_id: action.messageId,
          });

    if (result.error) {
      const errorMessage = result.error.message;
      const status = correspondenceErrorStatus(errorMessage);
      if (status === 500) {
        console.error("Unable to complete a correspondence action:", errorMessage);
        return response({ error: "The letter action could not be completed." }, status);
      }
      return response({ error: errorMessage.split(":").slice(1).join(":").trim() }, status);
    }
    if (!isRecord(result.data)) {
      console.error("The correspondence action returned an invalid result.");
      return response({ error: "The letter action could not be confirmed." }, 500);
    }
    return response(result.data);
  } catch (error) {
    console.error(
      "Unable to complete a correspondence action:",
      error instanceof Error ? error.message : "Unknown error",
    );
    return response({ error: "The letter action could not be completed." }, 500);
  }
}
