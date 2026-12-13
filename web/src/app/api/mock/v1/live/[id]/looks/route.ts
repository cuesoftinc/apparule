// Mock: GET /api/v1/live/{id}/looks: the show's running order.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getLiveScale } from "@/mocks/live-scale-store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse({
      items: getLiveScale().looks(actorUsername(request), id),
    });
  });
}

/** Mock: PUT /api/v1/live/{id}/looks: the host sets the running order. */
export async function PUT(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const { post_ids } = await readJson<{ post_ids: string[] }>(request);
    return jsonResponse({
      items: getLiveScale().setLooks(actorUsername(request), id, post_ids),
    });
  });
}
