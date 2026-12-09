// Mock: POST /api/v1/ads/events (api.md §2.10): impressions and clicks.
import { handle, noContent } from "@/mocks/http";

export async function POST() {
  return handle(() => noContent());
}
