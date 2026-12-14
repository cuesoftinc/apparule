// Mock: POST /api/v1/media/warm — starts the moderation gate if it is asleep;
// the mock gate is always ready.
import { handle, jsonResponse } from "@/mocks/http";

export async function POST() {
  return handle(async () => jsonResponse({ ready: true }, 202));
}
