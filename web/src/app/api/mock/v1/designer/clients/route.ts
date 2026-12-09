// Mock: GET/POST /api/v1/designer/clients — the designer's client book (R21).
import {
  actorUsername,
  handle,
  jsonResponse,
  paginate,
  readJson,
} from "@/mocks/http";
import { getStore } from "@/mocks/store";
import type { ClientInput } from "@/models/entities/client-book";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    const rows = getStore().clientBook.list(
      actorUsername(request),
      url.searchParams.get("q") ?? "",
      url.searchParams.get("sort") ?? "",
    );
    return jsonResponse(paginate(rows, url));
  });
}

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<Partial<ClientInput>>(request);
    return jsonResponse(
      getStore().clientBook.create(actorUsername(request), body),
      201,
    );
  });
}
