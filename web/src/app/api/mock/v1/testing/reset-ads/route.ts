// Mock test harness: POST /api/mock/v1/testing/reset-ads reseeds the ads
// store alone, so an Ads spec that resets between tests leaves the shared
// store (and other specs) alone.
import { handle, noContent } from "@/mocks/http";
import { resetAdsStore } from "@/mocks/ads-store";

export async function POST() {
  return handle(() => {
    resetAdsStore();
    return noContent();
  });
}
