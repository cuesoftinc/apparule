// Mock: GET /api/v1/moderation/instance-requests — the staff queue of cloud
// instance requests (staff only), open ones first.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(
      getStore().cloudRequests.queue(
        actorUsername(request),
        new URL(request.url).searchParams.get("status"),
      ),
    ),
  );
}
