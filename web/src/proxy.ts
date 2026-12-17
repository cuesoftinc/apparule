// Every page on a host that is not this deployment's own public one (staging, previews, localhost) is
// noindex: the header covers pages robots.txt alone cannot keep out of an index when they are linked from elsewhere.
//
// The host is read from X-Forwarded-Host, which a caller can set. So a noindex response is never stored by a shared cache (Cache-Control: private, no-store), so a spoofed request cannot
// leave noindex in front of the real host, and the link cards (/og) and static files are outside this proxy.
import { NextResponse, type NextRequest } from "next/server";
import { isForeignHost } from "@/lib/crawl-host";

export function proxy(request: NextRequest) {
  const response = NextResponse.next();
  if (isForeignHost(request.headers)) {
    response.headers.set("X-Robots-Tag", "noindex, nofollow");
    response.headers.set("Cache-Control", "private, no-store");
  }
  return response;
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon.ico|api/|og/).*)"],
};
