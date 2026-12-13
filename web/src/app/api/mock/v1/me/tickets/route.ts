// Mock: GET /api/v1/me/tickets.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(getLiveStore().myTickets(actorUsername(request))),
  );
}
