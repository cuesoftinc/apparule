// Mock: PUT /api/v1/me/age-band (the age step; D72 keeps no date of birth).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function PUT(request: Request) {
  return handle(async () => {
    const body = await readJson<{ band?: string; parent_consent?: boolean }>(
      request,
    );
    return jsonResponse(
      getStore().setAgeBand(
        actorUsername(request),
        body.band ?? "",
        body.parent_consent === true,
      ),
    );
  });
}
