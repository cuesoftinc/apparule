// Mock: GET /api/v1/posts/{id}/review — where a held post's review stands,
// for its owner only (flows/trust-safety.md §1, "Under review").
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getStore().reviewStatus(actorUsername(request), id));
  });
}
