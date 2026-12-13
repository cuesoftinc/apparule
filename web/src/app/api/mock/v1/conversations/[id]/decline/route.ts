// Mock: POST /api/v1/conversations/{id}/decline — hides the request and mutes
// that sender for 30 days.
import { actorUsername, handle, noContent } from "@/mocks/http";
import { declineRequest } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return handle(async () => {
    const { id } = await params;
    declineRequest(getStore(), id, actorUsername(request));
    return noContent();
  });
}
