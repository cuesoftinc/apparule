// Mock: GET/PATCH/DELETE /api/v1/posts/{id} (public permalink /p/{id}).
import { actorUsername, handle, jsonResponse, noContent } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { getReelsStore, isReelId } from "@/mocks/reels-store";
import { getLiveStore } from "@/mocks/live-store";
import { asFeedItem } from "@/mocks/stories";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    // A Reel answers in its own shape, as api/common PostOrReel does.
    if (isReelId(id)) return jsonResponse(getReelsStore().reel(id));
    return jsonResponse(
      asFeedItem(getStore().post(id, actorUsername(request))),
    );
  });
}

export async function PATCH(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const patch = (await request.json()) as Parameters<
      ReturnType<typeof getStore>["updatePost"]
    >[2];
    return jsonResponse(
      getStore().updatePost(id, actorUsername(request), patch),
    );
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    // A live replay is the host's recording made watchable; deleting it keeps the recording.
    if (getLiveStore().isReplayPost(id)) {
      getLiveStore().deleteReplay(actorUsername(request), id);
      return noContent();
    }
    getStore().deletePost(id, actorUsername(request));
    return noContent();
  });
}
