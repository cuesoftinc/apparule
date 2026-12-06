// Mock: GET /api/v1/live — now, upcoming and replays (api.md §2.9).
import { handle, jsonResponse } from "@/mocks/http";
import { liveBoard } from "@/mocks/live-board";

export async function GET() {
  return handle(() => jsonResponse(liveBoard()));
}
