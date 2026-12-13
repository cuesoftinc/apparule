// Mock: POST /api/v1/conversations/{id}/members — the group owner adds people.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { addMembers } from "@/mocks/messages-store";
import { getStore } from "@/mocks/store";

export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ members?: string[] }>(request);
    return jsonResponse(
      addMembers(getStore(), id, actorUsername(request), body.members ?? []),
    );
  });
}
