// Mock: POST /api/v1/requests/{id}/review — the shopper rates a delivered,
// paid order once (R48).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{
      rating?: number;
      body?: string;
      photo_ids?: string[];
    }>(request);
    return jsonResponse(
      getStore().createReview(id, actorUsername(request), body),
      201,
    );
  });
}
