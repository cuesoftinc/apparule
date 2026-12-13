// Mock: GET /api/v1/posts/{id}/reviews — reviews of orders placed from one
// look (R48).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(
      getStore().reviewsOf({ post: id }, actorUsername(request)),
    );
  });
}
