// Mock: PUT /api/v1/posts/{id}/model-tags — replaces the models tagged in a look (author only, up to five).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";

type Params = { params: Promise<{ id: string }> };

export async function PUT(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ usernames?: string[] }>(request);
    return jsonResponse({
      model_tags: getModelsStore().setTags(
        actorUsername(request),
        id,
        body.usernames ?? [],
      ),
    });
  });
}
