// Mock: GET /api/v1/profiles/{username}/reels — a designer's Reels grid.
import { handle, jsonResponse, paginate } from "@/mocks/http";
import { getReelsStore } from "@/mocks/reels-store";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ username: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { username } = await params;
    getStore().accountByUsername(username);
    return jsonResponse(
      paginate(getReelsStore().profileReels(username), new URL(request.url)),
    );
  });
}
