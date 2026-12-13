// Mock: PATCH /api/v1/me/language — the interface language the account's server text is written in.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function PATCH(request: Request) {
  return handle(async () => {
    const { language } = await readJson<{ language?: unknown }>(request);
    return jsonResponse(
      getStore().setLanguage(actorUsername(request), language),
    );
  });
}
