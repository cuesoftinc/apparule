// Mock test harness: POST /api/mock/v1/testing/live-viewers {id, viewers}
// pins a room's audience, so a spec can walk a busy or overflowing room.
import { handle, noContent, readJson } from "@/mocks/http";
import { getLiveScale } from "@/mocks/live-scale-store";

export async function POST(request: Request) {
  return handle(async () => {
    const { id, viewers } = await readJson<{
      id: string;
      viewers: number | null;
    }>(request);
    getLiveScale().setViewers(id, viewers);
    return noContent();
  });
}
