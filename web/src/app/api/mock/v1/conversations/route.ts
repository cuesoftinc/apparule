// Mock: POST /api/v1/conversations — a direct chat (idempotent by pair: 200
// with the existing one) or a group of 2 to 31 others (201).
import {
  actorUsername,
  handle,
  jsonResponse,
  readJson,
} from "@/mocks/http";
import { createConversation } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";
import type { ConversationCreate } from "@/models";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<ConversationCreate>(request);
    const store = getStore();
    const actor = actorUsername(request);
    const key = request.headers.get("idempotency-key");
    const out = store.idempotent(
      key ? `${actor}:POST/conversations:${key}` : null,
      JSON.stringify(body),
      () => createConversation(store, actor, body),
    );
    return jsonResponse(out.conversation, out.created ? 201 : 200);
  });
}
