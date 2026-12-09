// Mock: GET /api/v1/profiles/{username}/tagged — the looks this account is
// tagged in as a model.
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
