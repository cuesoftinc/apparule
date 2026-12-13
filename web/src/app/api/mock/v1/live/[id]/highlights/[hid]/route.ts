// Mock: DELETE /api/v1/live/{id}/highlights/{hid}.
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getLiveScale } from "@/mocks/live-scale-store";

type Params = { params: Promise<{ id: string; hid: string }> };

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id, hid } = await params;
    getLiveScale().discard(actorUsername(request), id, hid);
    return noContent();
  });
}
