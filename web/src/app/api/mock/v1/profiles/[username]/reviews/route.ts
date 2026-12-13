// Mock: GET /api/v1/profiles/{username}/reviews — a designer's reviews with
// their average and count (R48).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ username: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { username } = await params;
    return jsonResponse(
      getStore().reviewsOf({ designer: username }, actorUsername(request)),
    );
  });
}
