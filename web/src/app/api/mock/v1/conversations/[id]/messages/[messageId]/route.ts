// Mock: DELETE /api/v1/conversations/{id}/messages/{message_id} — the sender
// deletes for everyone (a tombstone).
import { actorUsername, handle, noContent } from "@/mocks/http";
import { deleteMessage } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

export async function DELETE(
  request: Request,
  { params }: { params: Promise<{ id: string; messageId: string }> },
) {
  return handle(async () => {
    const { id, messageId } = await params;
    deleteMessage(getStore(), id, messageId, actorUsername(request));
    return noContent();
  });
}
