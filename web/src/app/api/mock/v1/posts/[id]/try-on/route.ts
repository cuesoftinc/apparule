// Mock: GET /api/v1/posts/{id}/try-on — the look with its 3D garment.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { tryOnLook } from "@/mocks/try-on-store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    return jsonResponse(tryOnLook(id, actorUsername(request)));
  });
}
