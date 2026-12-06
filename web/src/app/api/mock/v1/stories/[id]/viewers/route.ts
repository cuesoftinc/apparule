// Mock: GET /api/v1/stories/{id}/viewers — author only, newest view first.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { storyViewers } from "@/mocks/stories";

export async function GET(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(storyViewers(getStore(), id, actorUsername(request)));
  });
}
