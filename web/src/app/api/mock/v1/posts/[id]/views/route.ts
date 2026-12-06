// Mock: POST /api/v1/posts/{id}/views: batched Reel views, 204 always.
import { handle, noContent, readJson } from "@/mocks/http";
import { getReelsStore } from "@/mocks/reels-store";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{
      views?: { post_id: string; watched_ms: number }[];
    }>(request);
    getReelsStore().recordViews((body.views ?? []).slice(0, 20));
    return noContent();
  });
}
