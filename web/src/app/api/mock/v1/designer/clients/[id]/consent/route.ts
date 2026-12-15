// Mock: POST /api/v1/designer/clients/{id}/consent — ask a client with no
// Apparule account for consent by link (#404); DELETE cancels a link nobody answered.
import {
  actorUsername,
  handle,
  jsonResponse,
  noContent,
  readJson,
} from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Ctx = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Ctx) {
  return handle(async () =>
    jsonResponse(
      getStore().clientBook.askConsent(
        actorUsername(request),
        (await params).id,
        await readJson<{ measures?: string[] }>(request),
      ),
    ),
  );
}

export async function DELETE(request: Request, { params }: Ctx) {
  return handle(async () => {
    getStore().clientBook.cancelConsent(
      actorUsername(request),
      (await params).id,
    );
    return noContent();
  });
}
