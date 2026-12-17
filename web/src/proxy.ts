// Every page on a host that is not this deployment's own public one (staging, previews, localhost) is
// noindex: the header covers pages robots.txt alone cannot keep out of an index when they are linked from elsewhere.
//
// The host is read from X-Forwarded-Host, which a caller can set. So a noindex response is never stored by a shared cache (Cache-Control: private, no-store), so a spoofed request cannot
// leave noindex in front of the real host, and the link cards (/og), the API and every path ending in a file extension (public files, which App Hosting
// serves without the server, and the robots, sitemap and manifest routes) are outside this proxy.
import { NextResponse, type NextRequest } from "next/server";
import { isForeignHost } from "@/lib/crawl-host";
import { isOpenSourceEdition } from "@/lib/edition";

// The open-source edition's host serves test data on staging and a self-hoster's own people elsewhere: its profiles, looks,
// Reels and events are never indexed, though its marketing pages may be.
const USER_CONTENT = /^\/(u|p|reels|e)\//;

export function proxy(request: NextRequest) {
  const response = NextResponse.next();
  if (isOpenSourceEdition() && USER_CONTENT.test(request.nextUrl.pathname))
    response.headers.set("X-Robots-Tag", "noindex, nofollow");
  if (isForeignHost(request.headers)) {
    response.headers.set("X-Robots-Tag", "noindex, nofollow");
    response.headers.set("Cache-Control", "private, no-store");
  }
  return response;
}

export const config = {
  // Not the framework, the API, the cards, or any path ending in a file extension, except under /u/, whose last segment may be a
  // dotted username (post, Reel and event ids have no dot, and public/reels holds files).
  matcher: ["/((?!_next/|api/|og/|(?!u/).*\\.[A-Za-z0-9]{2,5}$).*)"],
};
