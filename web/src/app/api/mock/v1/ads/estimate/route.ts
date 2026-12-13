// Mock: POST /api/v1/ads/estimate (api.md §2.10).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getAdsStore } from "@/mocks/ads-store";
import type { AdEstimateRequest } from "@/models/entities/ads";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<AdEstimateRequest>(request);
    return jsonResponse(getAdsStore().estimate(actorUsername(request), body));
  });
}
