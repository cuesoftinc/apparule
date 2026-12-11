// Mock: PUT /api/v1/requests/{id}/shipping/parcel — the designer corrects the parcel.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import type { ShippingParcel } from "@/models";

type Params = { params: Promise<{ id: string }> };

export async function PUT(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<ShippingParcel>(request);
    return jsonResponse(
      getStore().setShippingParcel(id, actorUsername(request), body),
    );
  });
}
