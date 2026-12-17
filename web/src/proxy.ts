// Every page on a host that is not this deployment's own public one (staging, previews, localhost) is
// noindex: the header covers pages robots.txt alone cannot keep out of an index when they are linked from elsewhere.
import { NextResponse, type NextRequest } from "next/server";
import { isForeignHost } from "@/lib/crawl-host";

export function proxy(request: NextRequest) {
  const response = NextResponse.next();
  if (isForeignHost(request.headers))
    response.headers.set("X-Robots-Tag", "noindex, nofollow");
  return response;
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon.ico|api/).*)"],
};
