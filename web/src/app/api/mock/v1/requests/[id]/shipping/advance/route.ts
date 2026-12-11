// Mock only: the carrier reports the next step of the parcel. The API takes
// the same events by signed webhook (POST /webhooks/shipping) or polling.
import { handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function POST(_request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(getStore().advanceTracking(id));
  });
}
