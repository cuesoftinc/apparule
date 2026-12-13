// Mock: DELETE /api/v1/event-invites/{id} (the host withdraws a pending invite).
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    getLiveStore().withdrawInvite(actorUsername(request), id);
    return noContent();
  });
}
