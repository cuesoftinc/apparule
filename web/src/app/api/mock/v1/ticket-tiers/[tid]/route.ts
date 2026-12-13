// Mock: PATCH/DELETE /api/v1/ticket-tiers/{tid} (organiser contract).
import {
  actorUsername,
  handle,
  jsonResponse,
  noContent,
  readJson,
} from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";
import type { TicketTierWrite } from "@/models/entities/ticketing";

type Params = { params: Promise<{ tid: string }> };

export async function PATCH(request: Request, { params }: Params) {
  return handle(async () => {
    const { tid } = await params;
    const body = await readJson<Partial<TicketTierWrite>>(request);
    return jsonResponse(
      getLiveStore().updateTier(actorUsername(request), tid, body),
    );
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { tid } = await params;
    getLiveStore().removeTier(actorUsername(request), tid);
    return noContent();
  });
}
