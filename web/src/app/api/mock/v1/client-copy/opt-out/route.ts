// Mock: POST /api/v1/client-copy/opt-out {token} — stop copies to this contact.
import { handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{ token?: string }>(request);
    return jsonResponse(getStore().clientBook.copyOptOut(body.token ?? ""));
  });
}
