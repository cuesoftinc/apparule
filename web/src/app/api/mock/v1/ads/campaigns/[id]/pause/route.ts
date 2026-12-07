// Mock: POST /api/v1/ads/campaigns/{id}/pause (api.md §2.10).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getAdsStore } from "@/mocks/ads-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getAdsStore().pause(actorUsername(request), id));
  });
}
