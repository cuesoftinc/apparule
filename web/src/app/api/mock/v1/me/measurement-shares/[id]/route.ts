// Mock: DELETE /api/v1/me/measurement-shares/{id} — decline or revoke (R5).
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Ctx = { params: Promise<{ id: string }> };

export async function DELETE(request: Request, { params }: Ctx) {
  return handle(async () => {
    getStore().clientBook.revoke(actorUsername(request), (await params).id);
    return noContent();
  });
}
