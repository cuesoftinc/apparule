// Mock: GET/POST /api/v1/live/{id}/comments, api.md §2.9.
import {
  actorUsername,
  handle,
  jsonResponse,
  parseLimit,
  readJson,
} from "@/mocks/http";
import { getLiveScale } from "@/mocks/live-scale-store";
import { getLiveStore } from "@/mocks/live-store";
import { MockApiError } from "@/mocks/http";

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
    const viewer = actorUsername(request);
    const stream = getLiveStore().stream(viewer, id);
    const facts = getLiveScale().facts(id, stream);
    if (facts.load.chat === "closed" && viewer !== stream.host.username) {
      throw new MockApiError(
        "chat_degraded",
        "Chat is closed while the room is this full",
        409,
      );
    }
    return jsonResponse(getLiveStore().comment(viewer, id, body), 201);
  });
}
