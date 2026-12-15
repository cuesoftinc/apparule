// Mock: POST /api/v1/client-consent/open {token} (the shop customer's page; no session).
// `demo-consent` opens a fresh ask on the first client in the book.
import { handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{ token?: string }>(request);
    return jsonResponse(getStore().clientBook.consentView(body.token ?? ""));
  });
}
