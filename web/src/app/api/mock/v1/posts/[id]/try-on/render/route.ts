// Mock: POST /api/v1/posts/{id}/try-on/render — 202 while rendering, then 200
// with the picture (a labelled stand-in); 409 no_person and consent_required.
// DELETE removes the caller's pictures of the look (204).
import {
  actorUsername,
  handle,
  jsonResponse,
  noContent,
  readJson,
} from "@/mocks/http";
import { deleteRender, renderPicture } from "@/mocks/try-on-store";

type Params = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{
      fabric_id?: string | null;
      colour_id?: string | null;
    }>(request).catch(() => ({}));
    const answer = renderPicture(id, actorUsername(request), body);
    return jsonResponse(answer, answer.status === "ready" ? 200 : 202);
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    deleteRender(id, actorUsername(request));
    return noContent();
  });
}
