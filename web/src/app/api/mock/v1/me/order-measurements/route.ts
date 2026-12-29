// Mock: GET /api/v1/me/order-measurements — what an order placed now would send.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(getStore().orderMeasurements(actorUsername(request))),
  );
}
