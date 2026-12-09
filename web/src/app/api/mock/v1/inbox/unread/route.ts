// Mock: GET /api/v1/inbox/unread — counts for the badge and the Requests dot.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { unreadCounts } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(unreadCounts(getStore(), actorUsername(request))),
  );
}
