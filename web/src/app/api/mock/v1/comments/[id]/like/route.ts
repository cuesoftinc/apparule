// Mock: POST/DELETE /api/v1/comments/{id}/like: idempotent comment like, on a
// post comment or a Reel comment.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getReelsStore } from "@/mocks/reels-store";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

async function toggle(request: Request, { params }: Params, on: boolean) {
  return handle(async () => {
    const { id } = await params;
    const store = getStore();
    if (store.hasComment(id)) {
      return jsonResponse(store.setCommentLike(id, actorUsername(request), on));
    }
    return jsonResponse(getReelsStore().setCommentLike(id, on));
  });
}

export const POST = (request: Request, ctx: Params) =>
  toggle(request, ctx, true);
export const DELETE = (request: Request, ctx: Params) =>
  toggle(request, ctx, false);
