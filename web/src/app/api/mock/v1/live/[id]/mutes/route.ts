// Mock: POST /api/v1/live/{id}/mutes: the host mutes a viewer.
import { actorUsername, handle, noContent, readJson } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const { account_id } = await readJson<{ account_id: string }>(request);
    getLiveStore().muteViewer(actorUsername(request), id, account_id);
    return noContent();
  });
}
