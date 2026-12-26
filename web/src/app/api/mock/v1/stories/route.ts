// Mock: POST /api/v1/stories — one story from an uploaded item (api.md §2.6).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { createStory, storyView } from "@/mocks/stories";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{
      media_id?: string;
      audience?: string;
      text_overlay?: string;
      look_post_id?: string;
    }>(request);
    const store = getStore();
    const actor = actorUsername(request);
    const row = createStory(store, actor, body);
    return jsonResponse(storyView(store, row, actor), 201);
  });
}
