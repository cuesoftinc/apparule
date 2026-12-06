// Mock: POST/DELETE /api/v1/events/{id}/rsvp, api.md §2.9 (idempotent).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";
import type { RsvpState } from "@/models/entities/live";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const { state } = await readJson<{ state: RsvpState }>(request);
    return jsonResponse(getLiveStore().rsvp(actorUsername(request), id, state));
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getLiveStore().rsvp(actorUsername(request), id, null));
  });
}
