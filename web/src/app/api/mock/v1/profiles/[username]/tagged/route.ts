// Mock: GET /api/v1/profiles/{username}/tagged — the looks this account is
// tagged in as a model.
import {
  MockApiError,
  actorUsername,
  handle,
  jsonResponse,
  paginate,
} from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";

type Params = { params: Promise<{ username: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { username } = await params;
    const url = new URL(request.url);
    try {
      return jsonResponse(
        getModelsStore().taggedPosts(actorUsername(request), username, url),
      );
    } catch (error) {
      // an account that is not a visible model is tagged in nothing
      if (error instanceof MockApiError && error.status === 404)
        return jsonResponse(paginate([], url));
      throw error;
    }
  });
}
