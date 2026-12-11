// Mock: POST /api/v1/moderation/instance-requests/{id}/status — staff move a
// cloud instance request along its status enum; the requester is notified.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import type { InstanceStatusInput } from "@/models";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<Partial<InstanceStatusInput>>(request);
    return jsonResponse(
      getStore().cloudRequests.setStatus(actorUsername(request), id, body),
    );
  });
}
