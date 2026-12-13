// Mock: POST /api/v1/models/{username}/bookings — a booking request (Idempotency-Key honoured).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";
import { getStore } from "@/mocks/store";
import type { BookingWrite } from "@/models/entities/modelling";

type Params = { params: Promise<{ username: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { username } = await params;
    const body = await readJson<BookingWrite>(request);
    const actor = actorUsername(request);
    const key = request.headers.get("idempotency-key");
    const booking = getStore().idempotent(
      key ? `${actor}:POST/models/${username}/bookings:${key}` : null,
      JSON.stringify(body),
      () => getModelsStore().createBooking(actor, username, body),
    );
    return jsonResponse(booking, 201);
  });
}
