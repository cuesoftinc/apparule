// Mock: GET/POST /api/v1/live/{id}/comments, api.md §2.9.
import {
  actorUsername,
  handle,
  jsonResponse,
  parseLimit,
  readJson,
} from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(
      getLiveStore().comments(id, parseLimit(new URL(request.url))),
    );
  });
}

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const { body } = await readJson<{ body: string }>(request);
    return jsonResponse(
      getLiveStore().comment(actorUsername(request), id, body),
      201,
    );
  });
}
