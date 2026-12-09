// Mock: POST /api/v1/events/{id}/tickets/checkout (test mode only).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ tier_id: string; quantity: number }>(request);
    return jsonResponse(
      getLiveStore().checkout(
        actorUsername(request),
        id,
        body,
        request.headers.get("Idempotency-Key"),
      ),
      201,
    );
  });
}
