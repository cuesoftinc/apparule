// Mock: GET and POST /api/v1/moderation/requests/{id}/messages — staff read the thread of a dispute and write into it.
import {
  actorUsername,
  handle,
  jsonResponse,
  paginate,
  readJson,
} from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(
      paginate(
        getStore().staffMessages(id, actorUsername(request)),
        new URL(request.url),
      ),
    );
  });
}

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ body?: string }>(request);
    return jsonResponse(
      getStore().staffPostMessage(id, actorUsername(request), body.body ?? ""),
      201,
    );
  });
}
