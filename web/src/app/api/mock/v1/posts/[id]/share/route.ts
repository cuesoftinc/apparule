// Mock: POST /api/v1/posts/{id}/share: counts one share.
import { handle, jsonResponse } from "@/mocks/http";
import { getReelsStore } from "@/mocks/reels-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(_request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getReelsStore().share(id));
  });
}
