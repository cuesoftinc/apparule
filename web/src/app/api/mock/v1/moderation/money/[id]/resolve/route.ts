// Mock: POST /api/v1/moderation/money/{id}/resolve — staff close a money outcome with a note.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ note?: string }>(request);
    return jsonResponse(
      getStore().money.resolve(id, actorUsername(request), body.note ?? ""),
    );
  });
}
