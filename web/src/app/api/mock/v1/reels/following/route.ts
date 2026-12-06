// Mock: GET /api/v1/reels/following: Reels from followed designers.
import { handle, jsonResponse, parseLimit } from "@/mocks/http";
import { getReelsStore } from "@/mocks/reels-store";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    return jsonResponse(
      getReelsStore().list(
        "following",
        url.searchParams.get("cursor"),
        parseLimit(url),
      ),
    );
  });
}
