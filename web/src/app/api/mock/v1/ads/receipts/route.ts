// Mock: GET /api/v1/ads/receipts (api.md §2.10).
import { actorUsername, handle, jsonResponse, parseLimit } from "@/mocks/http";
import { getAdsStore } from "@/mocks/ads-store";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    return jsonResponse(
      getAdsStore().receipts(
        actorUsername(request),
        url.searchParams.get("cursor"),
        parseLimit(url),
      ),
    );
  });
}
