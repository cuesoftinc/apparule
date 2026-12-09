// Mock: GET /api/v1/models/{username} — one model's portfolio profile.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";

type Params = { params: Promise<{ username: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { username } = await params;
    return jsonResponse(getModelsStore().get(actorUsername(request), username));
  });
}
