// Mock: GET and POST /api/v1/conversations/{id}/messages — before pages older
// (newest first), after catches up (oldest first); send honours the
// Idempotency-Key (the client's message id).
import {
  actorUsername,
  handle,
  jsonResponse,
  parseLimit,
  readJson,
} from "@/mocks/http";
import { listMessages, sendMessage } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";
import type { MessageCreate } from "@/models";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const url = new URL(request.url);
    return jsonResponse(
      listMessages(getStore(), id, actorUsername(request), {
        before: url.searchParams.get("before") ?? undefined,
        after: url.searchParams.get("after") ?? undefined,
        limit: parseLimit(url),
      }),
    );
  });
}

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<MessageCreate>(request);
    const store = getStore();
    const actor = actorUsername(request);
    const key = request.headers.get("idempotency-key");
    const message = store.idempotent(
      key ? `${actor}:POST/conversations/${id}/messages:${key}` : null,
      JSON.stringify(body),
      () => sendMessage(store, id, actor, body),
    );
    return jsonResponse(message, 201);
  });
}
