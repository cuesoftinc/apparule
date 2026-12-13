// Mock: PUT /api/v1/me/age-band (api.md: the age step; 13 to 17 emails the
// parent or guardian a link to approve the account, so here it waits).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function PUT(request: Request) {
  return handle(async () => {
    const body = await readJson<{
      band?: string;
      parent_consent?: boolean;
      parent_email?: string;
      parent_name?: string;
    }>(request);
    return jsonResponse(getStore().setAgeBand(actorUsername(request), body));
  });
}
