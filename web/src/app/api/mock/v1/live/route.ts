// Mock: GET /api/v1/live (the Runways home) and POST /api/v1/live (go live), api.md §2.9.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";
import { getLiveScale } from "@/mocks/live-scale-store";
import type { LiveStartInput } from "@/models/entities/live";

export async function GET(request: Request) {
  return handle(() => {
    const home = getLiveStore().home(actorUsername(request));
    // Each row is a whole LiveStream, scale facts too; the API pages the
    // replays, so next_cursor is always on the answer.
    const whole = (rows: typeof home.now) =>
      rows.map((s) => ({ ...s, ...getLiveScale().facts(s.id, s) }));
    return jsonResponse({
      ...home,
      now: whole(home.now),
      upcoming: whole(home.upcoming),
      next_cursor: null,
    });
  });
}

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<LiveStartInput>(request);
    return jsonResponse(
      getLiveStore().create(actorUsername(request), body),
      201,
    );
  });
}
