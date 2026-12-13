// Mock: POST /api/v1/live/{id}/start, api.md §2.9.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getLiveStore().start(actorUsername(request), id), 200);
  });
}
