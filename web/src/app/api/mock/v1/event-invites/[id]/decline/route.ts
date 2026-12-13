// Mock: POST /api/v1/event-invites/{id}/decline (the invited designer, pending only).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(
      getLiveStore().respondInvite(actorUsername(request), id, "declined"),
    );
  });
}
