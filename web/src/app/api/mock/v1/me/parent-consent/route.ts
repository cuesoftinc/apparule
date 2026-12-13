// Mock: POST /api/v1/me/parent-consent (a new approval link).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{
      parent_email?: string;
      parent_name?: string;
    }>(request);
    return jsonResponse(
      getStore().sendParentConsent(
        actorUsername(request),
        body.parent_email ?? "",
        body.parent_name ?? "",
      ),
    );
  });
}
