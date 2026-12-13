// Mock: GET /api/v1/models?q=&city= — model discovery; minors and blocked pairs are never listed.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    return jsonResponse(
      getModelsStore().list(
        actorUsername(request),
        {
          q: url.searchParams.get("q") ?? undefined,
          city: url.searchParams.get("city") ?? undefined,
        },
        url,
      ),
    );
  });
}
