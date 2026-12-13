// Mock: PUT /api/v1/posts/{id}/try-on/choice — saves the caller's fabric and colour.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { saveChoice } from "@/mocks/try-on-store";

type Params = { params: Promise<{ id: string }> };

export async function PUT(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<{
      fabric_id?: string | null;
      colour_id?: string | null;
    }>(request);
    return jsonResponse(
      saveChoice(id, actorUsername(request), {
        fabric_id: body.fabric_id ?? null,
        colour_id: body.colour_id ?? null,
      }),
    );
  });
}
