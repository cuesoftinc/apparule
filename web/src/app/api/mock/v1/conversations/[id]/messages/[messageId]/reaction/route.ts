// Mock: PUT and DELETE /api/v1/conversations/{id}/messages/{message_id}/reaction
// — the viewer's one reaction on a message, read back as `my_reaction`.
import { actorUsername, handle, noContent, readJson } from "@/mocks/http";
import { setReaction } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

type Ctx = { params: Promise<{ id: string; messageId: string }> };

export async function PUT(request: Request, { params }: Ctx) {
  return handle(async () => {
    const { id, messageId } = await params;
    const { emoji } = await readJson<{ emoji?: string }>(request);
    setReaction(getStore(), id, messageId, actorUsername(request), emoji ?? "");
    return noContent();
  });
}

export async function DELETE(request: Request, { params }: Ctx) {
  return handle(async () => {
    const { id, messageId } = await params;
    setReaction(getStore(), id, messageId, actorUsername(request), null);
    return noContent();
  });
}
