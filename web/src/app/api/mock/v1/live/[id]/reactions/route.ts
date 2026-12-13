// Mock: POST /api/v1/live/{id}/reactions, api.md §2.9.
import { handle, noContent, readJson } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const { count } = await readJson<{ kind: string; count?: number }>(request);
    getLiveStore().react(id, Math.min(20, Math.max(1, count ?? 1)));
    return noContent();
  });
}
