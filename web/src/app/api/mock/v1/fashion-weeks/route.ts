// Mock: GET /api/v1/fashion-weeks, api.md §2.9.
import { handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

export async function GET() {
  return handle(() => jsonResponse({ items: getLiveStore().fashionWeeks() }));
}
