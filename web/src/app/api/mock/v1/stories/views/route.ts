// Mock: POST /api/v1/stories/views — marks stories seen (idempotent, author's
// count once per viewer).
import { actorUsername, handle, noContent, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { markSeen } from "@/mocks/stories";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{ ids?: string[] }>(request);
    markSeen(getStore(), actorUsername(request), (body.ids ?? []).slice(0, 50));
    return noContent();
  });
}
