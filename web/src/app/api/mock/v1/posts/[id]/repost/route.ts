// Mock: POST/DELETE /api/v1/posts/{id}/repost: idempotent toggle (C43);
// answers `{reposted, repost_count}`. Reels answer from the reels store, every
// other post from the main store.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getReelsStore } from "@/mocks/reels-store";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

function toggle(request: Request, id: string, on: boolean) {
  const store = getStore();
  if (store.posts.some((p) => p.id === id)) {
    const count = store.setRepost(id, actorUsername(request), on);
    return { reposted: on, repost_count: count };
  }
  return getReelsStore().setRepost(id, on);
}

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(toggle(request, id, true));
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(toggle(request, id, false));
  });
}
