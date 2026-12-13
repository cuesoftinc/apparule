// Mock: DELETE /api/v1/notifications/{id} — dismisses the caller's own row;
// 204 whether or not it is still there.
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function DELETE(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return handle(async () => {
    const { id } = await params;
    getStore().deleteNotification(actorUsername(request), id);
    return noContent();
  });
}
