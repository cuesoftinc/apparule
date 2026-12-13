// Mock: DELETE /api/v1/comments/{id}: the comment's author or the post's designer.
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    getStore().deleteComment(id, actorUsername(request));
    return noContent();
  });
}
