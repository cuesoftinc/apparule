// Mock: GET /api/v1/moderation/requests/{id} — staff read an order that has or had a dispute.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getStore().staffOrder(id, actorUsername(request)));
  });
}
