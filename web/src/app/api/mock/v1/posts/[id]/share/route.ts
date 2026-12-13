// Mock: POST /api/v1/posts/{id}/share: counts one share, on a post or a Reel.
import { handle, jsonResponse } from "@/mocks/http";
import { getReelsStore, isReelId } from "@/mocks/reels-store";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function POST(_request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(
      isReelId(id) ? getReelsStore().share(id) : getStore().sharePost(id),
    );
  });
}
