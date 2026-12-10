// Mock: GET /api/v1/moderation/disputes — orders under dispute (staff only).
import { actorUsername, handle, jsonResponse, paginate } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(
      paginate(
        getStore().disputedOrders(actorUsername(request)),
        new URL(request.url),
      ),
    ),
  );
}
