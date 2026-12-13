// Mock: GET /api/v1/ads/rate-card (api.md §2.10).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getAdsStore } from "@/mocks/ads-store";

export async function GET(request: Request) {
  return handle(() => {
    const query = new URL(request.url).searchParams;
    return jsonResponse(
      getAdsStore().rateCard(
        actorUsername(request),
        query.get("currency") ?? undefined,
        query.get("region"),
      ),
    );
  });
}
