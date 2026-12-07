// Mock: POST /api/v1/live/{id}/end, api.md §2.9.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getLiveStore().end(actorUsername(request), id), 200);
  });
}
