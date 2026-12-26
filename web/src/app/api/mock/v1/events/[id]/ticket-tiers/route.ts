// Mock: GET/POST /api/v1/events/{id}/ticket-tiers (organiser contract).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";
import type { TicketTierWrite } from "@/models/entities/ticketing";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse({
      ...getLiveStore().ticketTiers(actorUsername(request), id),
      next_cursor: null,
    });
  });
}

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<TicketTierWrite>(request);
    return jsonResponse(
      getLiveStore().addTier(actorUsername(request), id, body),
      201,
    );
  });
}
