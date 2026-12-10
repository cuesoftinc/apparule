// Mock: POST /api/v1/posts/{id}/garment-3d — attaches a ready sketch garment.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { attachSketch } from "@/mocks/try-on-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const { sketch_id } = await readJson<{ sketch_id?: string }>(request);
    attachSketch(actorUsername(request), id, sketch_id ?? "");
    return jsonResponse({ post_id: id, status: "ready" });
  });
}
