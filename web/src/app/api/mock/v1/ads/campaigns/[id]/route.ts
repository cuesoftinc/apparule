// Mock: GET/PATCH/DELETE /api/v1/ads/campaigns/{id} (api.md §2.10).
import {
  actorUsername,
  handle,
  jsonResponse,
  noContent,
  readJson,
} from "@/mocks/http";
import { getAdsStore } from "@/mocks/ads-store";
import type { AdCampaignPatch } from "@/models/entities/ads";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getAdsStore().campaign(actorUsername(request), id));
  });
}

export async function PATCH(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<AdCampaignPatch>(request);
    return jsonResponse(getAdsStore().update(actorUsername(request), id, body));
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    getAdsStore().remove(actorUsername(request), id);
    return noContent();
  });
}
