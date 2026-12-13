// Mock test harness: POST /api/mock/v1/testing/reset — reseeds the in-memory
// store. The store is dev-persistent (module singleton), so e2e suites call
// this to start from the canonical narrative regardless of server reuse.
// The `testing/` segment keeps it visibly outside the API contract (an
// underscore-prefixed folder would be a private, unrouted App Router dir).
import { handle, noContent } from "@/mocks/http";
import { resetReelsStore } from "@/mocks/reels-store";
import { resetStore } from "@/mocks/store";

export async function POST(request: Request) {
  return handle(() => {
    // `?only=reels` reseeds the Reels store alone, so a spec that resets
    // between tests leaves the shared main store (and other specs) alone.
    if (new URL(request.url).searchParams.get("only") !== "reels") {
      resetStore();
    }
    resetReelsStore();
    return noContent();
  });
}
