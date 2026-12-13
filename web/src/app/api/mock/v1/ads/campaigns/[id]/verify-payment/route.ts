// Mock: POST /api/v1/ads/campaigns/{id}/verify-payment (api.md §2.10).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getAdsStore } from "@/mocks/ads-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const { reference } = await readJson<{ reference: string }>(request);
    return jsonResponse(
      getAdsStore().verifyPayment(actorUsername(request), id, reference),
    );
  });
}
