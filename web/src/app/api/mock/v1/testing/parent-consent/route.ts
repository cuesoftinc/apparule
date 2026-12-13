// Mock test harness: POST /api/mock/v1/testing/parent-consent {kind, email?,
// name?, sent_at?} puts the signed-in account in one parent approval state, shaped
// as GET /me sends it (mocks/parent-consent-fixtures), so pictures and
// journeys show what a held teen sees. Outside the API contract (testing/).
import {
  actorUsername,
  handle,
  jsonResponse,
  readJson,
  MockApiError,
} from "@/mocks/http";
import {
  PARENT_CONSENT_FIXTURES,
  type ParentConsentFixture,
} from "@/mocks/parent-consent-fixtures";
import { getStore } from "@/mocks/store";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{
      kind?: string;
      email?: string;
      name?: string;
      sent_at?: string;
    }>(request);
    const kind = body.kind as ParentConsentFixture;
    if (!PARENT_CONSENT_FIXTURES.includes(kind)) {
      throw new MockApiError(
        "validation_failed",
        `kind must be one of ${PARENT_CONSENT_FIXTURES.join(", ")}`,
        422,
      );
    }
    return jsonResponse(
      getStore().setParentConsentAs(actorUsername(request), kind, {
        email: body.email,
        name: body.name,
        sentAt: body.sent_at,
      }),
    );
  });
}
