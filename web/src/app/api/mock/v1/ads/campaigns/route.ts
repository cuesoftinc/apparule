// Mock: GET/POST /api/v1/ads/campaigns (api.md §2.10).
import {
  actorUsername,
  handle,
  jsonResponse,
  parseLimit,
  readJson,
} from "@/mocks/http";
import { getAdsStore } from "@/mocks/ads-store";
import type { AdCampaignInput, AdStatus } from "@/models/entities/ads";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    return jsonResponse(
      getAdsStore().campaigns(
        actorUsername(request),
        (url.searchParams.get("status") as AdStatus | null) ?? null,
        url.searchParams.get("cursor"),
        parseLimit(url),
      ),
    );
  });
}

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<AdCampaignInput>(request);
    return jsonResponse(
      getAdsStore().create(actorUsername(request), body),
      201,
    );
  });
}
