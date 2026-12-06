// Mock: POST/DELETE /api/v1/posts/{id}/repost — idempotent toggle (C43);
// answers `{reposted, repost_count}`.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const count = getStore().setRepost(id, actorUsername(request), true);
    return jsonResponse({ reposted: true, repost_count: count });
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const count = getStore().setRepost(id, actorUsername(request), false);
    return jsonResponse({ reposted: false, repost_count: count });
  });
}
