// Mock: GET/PUT /api/v1/me/ship-from — the designer's pickup address for labels.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import type { ShippingAddress } from "@/models";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse({ ship_from: getStore().getShipFrom(actorUsername(request)) }),
  );
}

export async function PUT(request: Request) {
  return handle(async () => {
    const body = await readJson<ShippingAddress>(request);
    return jsonResponse({
      ship_from: getStore().setShipFrom(actorUsername(request), body),
    });
  });
}
