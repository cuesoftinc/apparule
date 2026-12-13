// Mock: PATCH /api/v1/live/{id}/settings: free or ticketed access.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import type { LiveAccess } from "@/models/entities/live";
import { getLiveScale } from "@/mocks/live-scale-store";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function PATCH(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const viewer = actorUsername(request);
    const { access } = await readJson<{ access?: LiveAccess }>(request);
    if (access) getLiveScale().setAccess(viewer, id, access);
    const stream = getLiveStore().stream(viewer, id);
    return jsonResponse({ ...stream, ...getLiveScale().facts(id, stream) });
  });
}
