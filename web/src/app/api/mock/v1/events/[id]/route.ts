// Mock: GET/PATCH /api/v1/events/{id}, api.md §2.9.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";
import type { EventStatus } from "@/models/entities/live";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getLiveStore().event(actorUsername(request), id));
  });
}

export async function PATCH(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ status?: EventStatus }>(request);
    return jsonResponse(
      getLiveStore().patchEvent(actorUsername(request), id, body),
    );
  });
}
