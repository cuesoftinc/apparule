// Mock: POST /api/v1/me/measurement-shares/{id}/accept (R5).
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Ctx = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Ctx) {
  return handle(async () =>
    jsonResponse(
      getStore().clientBook.accept(actorUsername(request), (await params).id),
    ),
  );
}
