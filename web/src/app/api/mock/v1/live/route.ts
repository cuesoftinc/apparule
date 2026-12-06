// Mock: GET /api/v1/live (the Runways home) and POST /api/v1/live (go live), api.md §2.9.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";
import type { LiveStartInput } from "@/models/entities/live";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(getLiveStore().home(actorUsername(request))),
  );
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
