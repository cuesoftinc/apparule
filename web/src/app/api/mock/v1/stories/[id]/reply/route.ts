// Mock: POST /api/v1/stories/{id}/reply — a reply or quick reaction; lands in
// the direct conversation with the author (api.md §2.6).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { replyToStory } from "@/mocks/stories";

export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ body?: string; reaction?: string }>(request);
    replyToStory(getStore(), id, actorUsername(request), body);
    return jsonResponse({ ok: true }, 201);
  });
}
