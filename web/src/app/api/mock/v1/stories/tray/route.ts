// Mock: GET /api/v1/stories/tray — the ring row (api.md §2.6): own ring first,
// then followed accounts with an unexpired story, live and unseen first.
import { actorUsername, handle, jsonResponse, paginate } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { storyTray } from "@/mocks/stories";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(
      paginate(
        storyTray(getStore(), actorUsername(request)),
        new URL(request.url),
      ),
    ),
  );
}
