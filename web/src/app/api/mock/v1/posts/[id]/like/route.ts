// Mock: POST/DELETE /api/v1/posts/{id}/like — idempotent toggle (MI-18).
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { getReelsStore, isReelId } from "@/mocks/reels-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    if (isReelId(id)) getReelsStore().setEngagement(id, "like", true);
    else getStore().setEngagement(id, actorUsername(request), "like", true);
    return noContent();
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    if (isReelId(id)) getReelsStore().setEngagement(id, "like", false);
    else getStore().setEngagement(id, actorUsername(request), "like", false);
    return noContent();
  });
}
