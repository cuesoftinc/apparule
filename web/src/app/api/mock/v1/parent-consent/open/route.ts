// Mock: POST /api/v1/parent-consent/open {token} (the parent or guardian's
// page; no session). Tokens: demo-pending, demo-approved, demo-declined,
// demo-expired, demo-replaced, demo-self.
import { handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{ token?: string }>(request);
    return jsonResponse(getStore().consentLink(body.token ?? ""));
  });
}
