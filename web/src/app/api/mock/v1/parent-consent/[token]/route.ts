// Mock: GET/POST /api/v1/parent-consent/{token} (the parent or guardian's
// page; no session). Tokens: demo-pending, demo-approved, demo-declined,
// demo-expired, demo-replaced.
import { handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ token: string }> };

export async function GET(_request: Request, { params }: Params) {
  return handle(async () =>
    jsonResponse(getStore().consentLink((await params).token)),
  );
}

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const body = await readJson<{ decision?: string }>(request);
    return jsonResponse(
      getStore().decideConsentLink((await params).token, body.decision ?? ""),
    );
  });
}
