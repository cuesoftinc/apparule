// Mock: GET /api/v1/blocks — the caller's blocked accounts, newest first.
import { actorUsername, handle, jsonResponse, paginate } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(async () => {
    const rows = getStore().blockedBy(actorUsername(request));
    return jsonResponse(paginate(rows, new URL(request.url)));
  });
}
