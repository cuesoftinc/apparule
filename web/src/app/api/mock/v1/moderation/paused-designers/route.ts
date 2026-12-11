// Mock: GET /api/v1/moderation/paused-designers — designers whose posts are paused (staff only).
import { actorUsername, handle, jsonResponse, paginate } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(
      paginate(
        getStore().pausedDesigners(actorUsername(request)),
        new URL(request.url),
      ),
    ),
  );
}
