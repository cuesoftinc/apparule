// Mock: GET/PATCH/DELETE /api/v1/designer/clients/{id} (R21).
import {
  actorUsername,
  handle,
  jsonResponse,
  noContent,
  readJson,
} from "@/mocks/http";
import { getStore } from "@/mocks/store";
import type { ClientInput } from "@/models/entities/client-book";

type Ctx = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Ctx) {
  return handle(async () =>
    jsonResponse(
      getStore().clientBook.detail(actorUsername(request), (await params).id),
    ),
  );
}

export async function PATCH(request: Request, { params }: Ctx) {
  return handle(async () => {
    const body = await readJson<Partial<ClientInput>>(request);
    return jsonResponse(
      getStore().clientBook.update(
        actorUsername(request),
        (await params).id,
        body,
      ),
    );
  });
}

export async function DELETE(request: Request, { params }: Ctx) {
  return handle(async () => {
    getStore().clientBook.remove(actorUsername(request), (await params).id);
    return noContent();
  });
}
