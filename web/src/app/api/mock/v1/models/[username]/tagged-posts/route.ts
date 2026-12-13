// Mock: GET /api/v1/models/{username}/tagged-posts — the looks a model is tagged in.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";

type Params = { params: Promise<{ username: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { username } = await params;
    return jsonResponse(
      getModelsStore().taggedPosts(
        actorUsername(request),
        username,
        new URL(request.url),
      ),
    );
  });
}
