// Mock: GET /api/v1/capabilities — TEST_MODE keeps every part available.
import { handle, jsonResponse } from "@/mocks/http";
import { ALL_CAPABILITIES } from "@/models/entities/capabilities";

export async function GET() {
  return handle(() => jsonResponse(ALL_CAPABILITIES));
}
