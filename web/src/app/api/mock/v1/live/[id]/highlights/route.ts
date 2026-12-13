// Mock: GET/POST /api/v1/live/{id}/highlights: the host's clips.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getLiveScale } from "@/mocks/live-scale-store";

type Params = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const store = getLiveScale();
    store.settle(id);
    return jsonResponse({
      items: store.highlights(actorUsername(request), id),
    });
  });
}

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{
      start_s: number;
      end_s: number;
      caption?: string;
    }>(request);
    return jsonResponse(
      getLiveScale().clip(
        actorUsername(request),
        id,
        body.start_s,
        body.end_s,
        body.caption,
      ),
      202,
    );
  });
}
