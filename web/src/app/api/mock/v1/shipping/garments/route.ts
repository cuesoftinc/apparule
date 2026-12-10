// Mock: GET /api/v1/shipping/garments — the garment types and the HS code of each fibre.
import { handle, jsonResponse } from "@/mocks/http";
import { GARMENTS } from "@/mocks/shipping";

export async function GET() {
  return handle(() => jsonResponse({ items: GARMENTS }));
}
