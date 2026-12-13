// Mock: GET/PATCH/DELETE /api/v1/events/{id}, api.md §2.9.
import {
  actorUsername,
  handle,
  jsonResponse,
  noContent,
  readJson,
} from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";
import type { EventStatus, EventWrite } from "@/models/entities/live";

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
    const body = await readJson<Partial<EventWrite> & { status?: EventStatus }>(
      request,
    );
    return jsonResponse(
      getLiveStore().patchEvent(actorUsername(request), id, body),
    );
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    getLiveStore().deleteEvent(actorUsername(request), id);
    return noContent();
  });
}
