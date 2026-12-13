// Mock: PUT /api/v1/requests/{id}/delivery — the shopper corrects the
// address until payment; a shipping quote for the old one is dropped.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import type { DeliveryAddress } from "@/models";

type Params = { params: Promise<{ id: string }> };

export async function PUT(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<DeliveryAddress>(request);
    return jsonResponse(
      getStore().updateDelivery(id, actorUsername(request), body),
    );
  });
}
