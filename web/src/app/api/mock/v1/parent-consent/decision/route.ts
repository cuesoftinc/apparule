// Mock: POST /api/v1/parent-consent/decision {token, decision: approve |
// decline | withdraw} (the parent or guardian's answer; no session).
import { handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{ token?: string; decision?: string }>(request);
    return jsonResponse(
      getStore().decideConsentLink(body.token ?? "", body.decision ?? ""),
    );
  });
}
