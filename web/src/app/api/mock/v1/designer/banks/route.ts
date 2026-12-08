// Mock: GET /api/v1/designer/banks — where payouts reach for the designer:
// the profile's own country and its banks (api.md §2.12).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(getStore().payoutBanks(actorUsername(request))),
  );
}
