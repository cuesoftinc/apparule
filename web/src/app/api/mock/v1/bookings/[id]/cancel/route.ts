// Mock: POST /api/v1/bookings/{id}/cancel
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getModelsStore().cancel(actorUsername(request), id));
  });
}
