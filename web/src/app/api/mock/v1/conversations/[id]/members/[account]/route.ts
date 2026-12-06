// Mock: DELETE /api/v1/conversations/{id}/members/{account} — the owner
// removes a member, or any member removes themself (leave).
import { actorUsername, handle, noContent } from "@/mocks/http";
import { removeMember } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

export async function DELETE(
  request: Request,
  { params }: { params: Promise<{ id: string; account: string }> },
) {
  return handle(async () => {
    const { id, account } = await params;
    removeMember(getStore(), id, actorUsername(request), account);
    return noContent();
  });
}
