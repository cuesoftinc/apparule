// Mock: POST /api/v1/client-consent/decision {token, decision, text_version, age_band, answered_by}
// — agree, decline or withdraw from the consent link.
import { handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{
      token?: string;
      decision?: string;
      text_version?: string;
      age_band?: string;
      answered_by?: string;
    }>(request);
    return jsonResponse(
      getStore().clientBook.consentDecide(body.token ?? "", body),
    );
  });
}
