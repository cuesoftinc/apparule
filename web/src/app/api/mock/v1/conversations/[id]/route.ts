// Mock: GET and PATCH /api/v1/conversations/{id} — members, mute state, the
// request when the caller is its recipient; rename (owner) and mute.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { conversationView, patchConversation } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(
      conversationView(getStore(), id, actorUsername(request)),
    );
  });
}

export async function PATCH(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{
      title?: string;
      muted_until?: string | null;
    }>(request);
    return jsonResponse(
      patchConversation(getStore(), id, actorUsername(request), body),
    );
  });
}
