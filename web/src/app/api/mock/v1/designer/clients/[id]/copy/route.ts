// Mock: POST /api/v1/designer/clients/{id}/copy — send the client their copy (R21);
// DELETE stops every link already sent.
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
      getStore().clientBook.sendCopy(
        actorUsername(request),
        (await params).id,
        await readJson<{ consent_confirmed?: boolean }>(request),
      ),
    ),
  );
}

export async function DELETE(request: Request, { params }: Ctx) {
  return handle(async () => {
    getStore().clientBook.revokeCopies(
      actorUsername(request),
      (await params).id,
    );
    return noContent();
  });
}
