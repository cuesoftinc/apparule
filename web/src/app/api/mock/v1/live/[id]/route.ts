// Mock: GET /api/v1/live/{id}, api.md §2.9.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveScale } from "@/mocks/live-scale-store";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const stream = getLiveStore().stream(actorUsername(request), id);
    return jsonResponse({ ...stream, ...getLiveScale().facts(id, stream) });
  });
}
