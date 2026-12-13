// Mock: the press, buyer and wholesale paths (press and buyer accounts). Every
// other unmatched mock path stays a 404.
import { NextResponse } from "next/server";
import { actorUsername, handle, jsonResponse, noContent } from "@/mocks/http";
import { getTradeStore } from "@/mocks/trade-store";

type Ctx = { params: Promise<{ rest: string[] }> };

async function serve(request: Request, { params }: Ctx): Promise<NextResponse> {
  return handle(async () => {
    const { rest } = await params;
    let body: Record<string, unknown> = {};
    if (request.method !== "GET" && request.method !== "DELETE") {
      body = (await request.json().catch(() => ({}))) as Record<
        string,
        unknown
      >;
    }
    const reply = getTradeStore().route(
      request.method,
      rest.map(decodeURIComponent).join("/"),
      actorUsername(request),
      body,
      new URL(request.url).searchParams,
    );
    if (!reply) return new NextResponse(null, { status: 404 });
    if (reply.csv !== undefined) {
      return new NextResponse(reply.csv, {
        status: 200,
        headers: {
          "Content-Type": "text/csv",
          "Content-Disposition": 'attachment; filename="line-sheet.csv"',
        },
      });
    }
    return reply.status === 204
      ? noContent()
      : jsonResponse(reply.body, reply.status);
  });
}

export const GET = serve;
export const POST = serve;
export const PUT = serve;
export const DELETE = serve;
