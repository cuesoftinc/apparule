// Mock: GET /api/v1/inbox?folder= — conversations and order threads, newest
// first; the Requests folder lists requested conversations (api.md §2.8).
import { actorUsername, handle, jsonResponse, paginate } from "@/mocks/http";
import { inbox } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    const folder =
      url.searchParams.get("folder") === "requests" ? "requests" : "primary";
    return jsonResponse(
      paginate(inbox(getStore(), actorUsername(request), folder), url),
    );
  });
}
