// Mock: PUT /api/v1/requests/{id}/shipping/customs — the designer confirms the declaration.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import type { CustomsItem } from "@/models";

type Params = { params: Promise<{ id: string }> };

export async function PUT(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ items: CustomsItem[] }>(request);
    return jsonResponse(
      getStore().setShippingCustoms(
        id,
        actorUsername(request),
        body.items ?? [],
      ),
    );
  });
}
