// Mock: POST /api/v1/live/{id}/comments/{cid}/hide: the host removes a comment.
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string; cid: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id, cid } = await params;
    getLiveStore().hideComment(actorUsername(request), id, cid);
    return noContent();
  });
}
