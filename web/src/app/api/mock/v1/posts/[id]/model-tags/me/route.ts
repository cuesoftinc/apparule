// Mock: DELETE /api/v1/posts/{id}/model-tags/me — a tagged model removes their own tag.
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";

type Params = { params: Promise<{ id: string }> };

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    getModelsStore().removeOwnTag(actorUsername(request), id);
    return noContent();
  });
}
