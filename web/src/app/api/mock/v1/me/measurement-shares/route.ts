// Mock: GET/POST /api/v1/me/measurement-shares — a client's own shares (R5).
import {
  actorUsername,
  handle,
  jsonResponse,
  paginate,
  readJson,
} from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(
      paginate(
        getStore().clientBook.myShares(actorUsername(request)),
        new URL(request.url),
      ),
    ),
  );
}

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{ designer?: string }>(request);
    return jsonResponse(
      getStore().clientBook.shareWith(
        actorUsername(request),
        body.designer ?? "",
      ),
      201,
    );
  });
}
