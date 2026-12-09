// Mock: POST /api/v1/ticket-orders/{id}/verify-payment (buyer only).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(
      getLiveStore().verifyPayment(actorUsername(request), id),
    );
  });
}
