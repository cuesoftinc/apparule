// Mock: POST /api/v1/moderation/designers/{username}/clear-pause — staff lift a designer's pause.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ username: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { username } = await params;
    getStore().clearDesignerPause(actorUsername(request), username);
    return jsonResponse({ ok: true });
  });
}
