// Mock: GET/POST /api/v1/instance-requests — the caller's own cloud instance
// requests, and a new one (consent-gated).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(getStore().cloudRequests.list(actorUsername(request))),
  );
}

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{ notes?: string }>(request);
    return jsonResponse(
      getStore().cloudRequests.request(
        actorUsername(request),
        body.notes ?? "",
      ),
      201,
    );
  });
}
