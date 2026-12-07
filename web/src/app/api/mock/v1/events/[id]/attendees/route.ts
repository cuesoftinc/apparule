// Mock: GET /api/v1/events/{id}/attendees, api.md §2.9 (host only).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";
import type { RsvpState } from "@/models/entities/live";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const state = new URL(request.url).searchParams.get("state");
    return jsonResponse(
      getLiveStore().attendees(
        actorUsername(request),
        id,
        (state === "interested" ? "interested" : "going") as RsvpState,
      ),
    );
  });
}
