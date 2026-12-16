// Mock: POST /api/v1/moderation/money/{id}/resend-payout — staff send a failed payout again.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getStore().money.resend(id, actorUsername(request)));
  });
}
