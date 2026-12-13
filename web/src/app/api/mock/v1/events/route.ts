// Mock: GET/POST /api/v1/events, api.md §2.9.
import {
  actorUsername,
  handle,
  jsonResponse,
  parseLimit,
  readJson,
} from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";
import type { EventWrite } from "@/models/entities/live";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    const q = url.searchParams;
    return jsonResponse(
      getLiveStore().listEvents(
        actorUsername(request),
        {
          city: q.get("city"),
          week: q.get("fashion_week"),
          from: q.get("from"),
          to: q.get("to"),
          mine: q.get("mine") === "true",
        },
        q.get("cursor"),
        parseLimit(url),
      ),
    );
  });
}

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<EventWrite>(request);
    return jsonResponse(
      getLiveStore().createEvent(actorUsername(request), body),
      201,
    );
  });
}
