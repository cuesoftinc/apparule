// Mock: POST /api/v1/client-copy/open {token} (the client's page; no session).
// `demo-copy` opens on the first client in the book.
import { handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{ token?: string }>(request);
    return jsonResponse(getStore().clientBook.copyView(body.token ?? ""));
  });
}
