// Mock: GET /api/v1/reels/following: Reels from followed designers; a blocked
// pair never sees each other's Reels.
import { actorUsername, handle, jsonResponse, parseLimit } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { getReelsStore } from "@/mocks/reels-store";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    return jsonResponse(
      getReelsStore().list(
        "following",
        url.searchParams.get("cursor"),
        parseLimit(url),
        (designer) =>
          getStore().blockedEither(actorUsername(request), designer),
      ),
    );
  });
}
