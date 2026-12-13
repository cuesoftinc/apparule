// Mock: POST /api/v1/requests/{id}/shipping/quotes — live rates for a quoted
// order, in its currency, from the mock carrier (R48).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getStore().quoteShipping(id, actorUsername(request)));
  });
}
