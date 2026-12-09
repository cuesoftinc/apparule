// Mock: POST /api/v1/live/{id}/join, api.md §2.9: a ticketed room admits
// the host and ticket holders; the answer carries the room's load.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveScale } from "@/mocks/live-scale-store";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const viewer = actorUsername(request);
    const stream = getLiveStore().stream(viewer, id);
    getLiveScale().admit(viewer, stream);
    const joined = getLiveStore().join(viewer, id);
    const facts = getLiveScale().facts(id, stream);
    return jsonResponse(
      { ...joined, playback_kind: facts.playback_kind, load: facts.load },
      200,
    );
  });
}
