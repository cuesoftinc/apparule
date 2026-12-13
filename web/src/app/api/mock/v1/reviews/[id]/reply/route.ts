// Mock: POST /api/v1/reviews/{id}/reply — the designer's one reply (R48).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{ body?: string }>(request);
    return jsonResponse(
      getStore().replyToReview(id, actorUsername(request), body.body ?? ""),
      201,
    );
  });
}
