// Mock: POST/DELETE /api/v1/designer/clients/{id}/share — ask a client's
// Apparule account to share its measurements, or end the link (R5).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Ctx = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Ctx) {
  return handle(async () => {
    const body = await readJson<{ username?: string }>(request);
    return jsonResponse(
      getStore().clientBook.requestShare(
        actorUsername(request),
        (await params).id,
        body.username ?? "",
      ),
    );
  });
}

export async function DELETE(request: Request, { params }: Ctx) {
  return handle(async () =>
    jsonResponse(
      getStore().clientBook.stopShare(
        actorUsername(request),
        (await params).id,
      ),
    ),
  );
}
