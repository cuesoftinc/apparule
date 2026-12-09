// Mock: GET /api/v1/live/{id}/looks: the show's running order.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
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
