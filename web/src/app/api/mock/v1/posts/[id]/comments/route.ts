// Mock: GET/POST /api/v1/posts/{id}/comments (body ≤500 chars).
import {
  actorUsername,
  handle,
  jsonResponse,
  paginate,
  readJson,
} from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { getReelsStore, isReelId } from "@/mocks/reels-store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const actor = actorUsername(request);
    // A blocked pair never sees each other's comments (flows/trust-safety.md §3).
    const comments = isReelId(id)
      ? getReelsStore()
          .commentsFor(id)
          .filter((c) => !getStore().blockedEither(actor, c.author.username))
      : getStore().commentsFor(id, actor);
    return jsonResponse(paginate(comments, new URL(request.url)));
  });
}

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ body?: string; parent_id?: string }>(request);
    if (isReelId(id)) {
      const me = getStore().accountByUsername(actorUsername(request));
      return jsonResponse(
        getReelsStore().addComment(
          id,
          { id: me.id, username: me.username, avatar_url: me.avatar_url },
          body.body ?? "",
          body.parent_id ?? null,
        ),
        201,
      );
    }
    const comment = getStore().addComment(
      id,
      actorUsername(request),
      body.body ?? "",
      body.parent_id ?? null,
    );
    return jsonResponse(comment, 201);
  });
}
