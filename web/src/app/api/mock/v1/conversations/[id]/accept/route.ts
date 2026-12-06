// Mock: POST /api/v1/conversations/{id}/accept — a request moves to Primary.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { acceptRequest } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(acceptRequest(getStore(), id, actorUsername(request)));
  });
}
