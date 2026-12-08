// Mock: GET /api/v1/fx-rates — indicative exchange rates.
import { handle, jsonResponse } from "@/mocks/http";
import { MOCK_FX_RATES } from "@/mocks/fx-rates";

export async function GET() {
  return handle(() => jsonResponse(MOCK_FX_RATES));
}
