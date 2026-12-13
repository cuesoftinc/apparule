// Mock: GET /api/v1/fashion-weeks/{slug}, api.md §2.9.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ slug: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { slug } = await params;
    return jsonResponse(
      getLiveStore().fashionWeek(actorUsername(request), slug),
    );
  });
}
