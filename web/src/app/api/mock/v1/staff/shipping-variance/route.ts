// Mock: GET /api/v1/staff/shipping-variance — staff reporting of label cost against shipping paid.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(getStore().shippingVariance(actorUsername(request))),
  );
}
