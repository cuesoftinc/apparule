// Mock: POST /api/v1/live/{id}/highlights/{hid}/post: a ready clip becomes a reel.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveScale } from "@/mocks/live-scale-store";

type Params = { params: Promise<{ id: string; hid: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id, hid } = await params;
    const store = getLiveScale();
    store.settle(id);
    return jsonResponse(
      store.postHighlight(actorUsername(request), id, hid),
      202,
    );
  });
}
