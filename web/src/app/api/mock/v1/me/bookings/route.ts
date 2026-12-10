// Mock: GET /api/v1/me/bookings?as=model|requester&state= — the booking inbox.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";
import type { BookingState } from "@/models/entities/modelling";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    const as = url.searchParams.get("as") === "model" ? "model" : "requester";
    const state = url.searchParams.get("state") as BookingState | null;
    return jsonResponse(
      getModelsStore().myBookings(actorUsername(request), as, state, url),
    );
  });
}
