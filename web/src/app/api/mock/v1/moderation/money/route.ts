// Mock: GET /api/v1/moderation/money — money outcomes that need a human (staff only).
import { actorUsername, handle, jsonResponse, paginate } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(
      paginate(
        getStore().money.list(actorUsername(request)),
        new URL(request.url),
      ),
    ),
  );
}
