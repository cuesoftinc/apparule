// Mock test harness: POST /api/mock/v1/testing/reset-live reseeds the live
// store alone, so a Live spec that resets between tests leaves the shared
// store (and other specs) alone.
import { handle, noContent } from "@/mocks/http";
import { resetLiveScale } from "@/mocks/live-scale-store";
import { resetLiveStore } from "@/mocks/live-store";

export async function POST() {
  return handle(() => {
    resetLiveStore();
    resetLiveScale();
    return noContent();
  });
}
