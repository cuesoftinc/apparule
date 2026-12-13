// Mock: GET /api/v1/reels: ranked Reels for You, cursor paged (api.md §2.7);
// a blocked pair never sees each other's Reels, and an adult no stranger
// 13 to 17 account's (D72).
import { actorUsername, handle, jsonResponse, parseLimit } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { getReelsStore } from "@/mocks/reels-store";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    return jsonResponse(
      getReelsStore().list(
        "reels",
        url.searchParams.get("cursor"),
        parseLimit(url),
        (designer) =>
          getStore().blockedEither(actorUsername(request), designer) ||
          !getStore().discoverableBy(actorUsername(request), designer),
      ),
    );
  });
}
