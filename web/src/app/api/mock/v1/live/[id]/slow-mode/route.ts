// Mock: POST /api/v1/live/{id}/slow-mode, api.md §2.9.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const { seconds } = await readJson<{ seconds: number }>(request);
    return jsonResponse(
      getLiveStore().slowMode(actorUsername(request), id, seconds),
    );
  });
}
