// Mock: POST /api/v1/ads/serves/{id}/hide (api.md §2.10).
import { handle, noContent } from "@/mocks/http";

export async function POST() {
  return handle(() => noContent());
}
