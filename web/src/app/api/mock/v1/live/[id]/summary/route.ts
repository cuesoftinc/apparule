// Mock: GET /api/v1/live/{id}/summary, api.md §2.9 (the host, once ended).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getLiveStore().summary(actorUsername(request), id));
  });
}
