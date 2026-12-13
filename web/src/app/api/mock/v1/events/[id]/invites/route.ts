// Mock: GET/POST /api/v1/events/{id}/invites (host only).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(
      getLiveStore().eventInvites(actorUsername(request), id),
    );
  });
}

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ username?: string; message?: string }>(
      request,
    );
    return jsonResponse(
      getLiveStore().invite(actorUsername(request), id, body),
      201,
    );
  });
}
