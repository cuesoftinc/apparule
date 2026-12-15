// Mock: PUT /api/v1/posts/{id}/hidden, api.md: a host hides a live replay or shows it again.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ id: string }> };

export async function PUT(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = (await request.json()) as { hidden?: boolean };
    return jsonResponse(
      getLiveStore().setReplayHidden(
        actorUsername(request),
        id,
        body.hidden === true,
      ),
    );
  });
}
