// Mock: POST /api/v1/moderation/requests/{id}/resolve — staff settle a
// dispute: delivered, refunded, or partial_refund with refund_cents.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ outcome?: string; refund_cents?: number }>(
      request,
    );
    return jsonResponse(
      getStore().resolveDispute(
        id,
        actorUsername(request),
        body.outcome ?? "",
        body.refund_cents,
      ),
    );
  });
}
