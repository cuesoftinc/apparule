// Mock: GET /api/v1/me/under-review: the caller's own items held for a check.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse({
      items: getStore().underReviewItems(actorUsername(request)),
      next_cursor: null,
    }),
  );
}
