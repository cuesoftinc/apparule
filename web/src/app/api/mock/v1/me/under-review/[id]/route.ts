// Mock: GET /api/v1/me/under-review/{id}: one held item of the caller's, or
// not_found for anyone else's.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getStore().underReviewItem(actorUsername(request), id));
  });
}
