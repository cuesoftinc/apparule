// Mock: GET /api/v1/countries — reference data (api.md §2.12).
import { handle, jsonResponse } from "@/mocks/http";
import { MOCK_COUNTRIES } from "@/mocks/countries";

export async function GET() {
  return handle(() =>
    jsonResponse({ items: MOCK_COUNTRIES, next_cursor: null }),
  );
}
