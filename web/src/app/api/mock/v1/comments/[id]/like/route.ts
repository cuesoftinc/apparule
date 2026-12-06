// Mock: POST/DELETE /api/v1/comments/{id}/like: idempotent comment like.
import { handle, jsonResponse } from "@/mocks/http";
import { getReelsStore } from "@/mocks/reels-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(_request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getReelsStore().setCommentLike(id, true));
  });
}

export async function DELETE(_request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getReelsStore().setCommentLike(id, false));
  });
}
