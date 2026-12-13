// Mock: POST /api/v1/stories — one story from an uploaded item (api.md §2.6).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { createStory } from "@/mocks/stories";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{
      media_id?: string;
      audience?: string;
      text_overlay?: string;
      look_post_id?: string;
    }>(request);
    const row = createStory(getStore(), actorUsername(request), body);
    return jsonResponse(
      {
        id: row.id,
        media_url: row.media_url,
        media_kind: row.media_kind,
        text_overlay: row.text_overlay,
        look: row.look,
        seen: true,
        created_at: row.created_at,
        expires_at: row.expires_at,
      },
      201,
    );
  });
}
