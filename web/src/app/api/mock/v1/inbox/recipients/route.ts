// Mock: GET /api/v1/inbox/recipients?q= — people the caller may message; an
// empty q lists the people they follow (New Message, New Group).
import { actorUsername, handle, jsonResponse, paginate } from "@/mocks/http";
import { recipients } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    return jsonResponse(
      paginate(
        recipients(
          getStore(),
          actorUsername(request),
          url.searchParams.get("q") ?? "",
        ),
        url,
      ),
    );
  });
}
