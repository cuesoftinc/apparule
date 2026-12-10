// Mock: POST /api/v1/requests/{id}/shipping/select — the shopper chooses a rate.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ rate_id?: string }>(request);
    return jsonResponse(
      getStore().selectShipping(id, actorUsername(request), body.rate_id ?? ""),
    );
  });
}
