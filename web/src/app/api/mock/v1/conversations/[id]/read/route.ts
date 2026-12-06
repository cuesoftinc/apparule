// Mock: POST /api/v1/conversations/{id}/read — the monotonic read marker.
import { actorUsername, handle, noContent } from "@/mocks/http";
import { markRead } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return handle(async () => {
    const { id } = await params;
    markRead(getStore(), id, actorUsername(request));
    return noContent();
  });
}
