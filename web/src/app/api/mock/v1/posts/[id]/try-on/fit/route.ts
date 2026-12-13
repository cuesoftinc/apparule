// Mock: POST /api/v1/posts/{id}/try-on/fit — 202 while fitting, then 200 with
// the shopper's body wearing the garment; 409 no_measurements; 404 no garment.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { fit } from "@/mocks/try-on-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const answer = fit(id, actorUsername(request));
    return jsonResponse(answer, answer.status === "ready" ? 200 : 202);
  });
}
