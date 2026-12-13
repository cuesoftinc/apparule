// Mock: GET /api/v1/profiles/{username}/stories — that account's unexpired
// stories in order; 404 when none or not allowed.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { accountStories } from "@/mocks/stories";

export async function GET(
  request: Request,
  { params }: { params: Promise<{ username: string }> },
) {
  return handle(async () => {
    const { username } = await params;
    return jsonResponse({
      items: accountStories(getStore(), username, actorUsername(request)),
      next_cursor: null,
    });
  });
}
