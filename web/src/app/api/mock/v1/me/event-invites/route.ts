// Mock: GET /api/v1/me/event-invites?state=pending.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(
      getLiveStore().myInvites(
        actorUsername(request),
        new URL(request.url).searchParams.get("state"),
      ),
    ),
  );
}
