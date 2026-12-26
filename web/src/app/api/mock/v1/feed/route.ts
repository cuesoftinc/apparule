// Mock: GET /api/v1/feed?tab=following|for_you — followed posts (default for
// the mock, api.md §2.3 keeps for_you the live default) or ranked For You with
// one Sponsored serve (D77); cursor pages come from a rank snapshot frozen per
// scroll session ([Decided] ranked pagination).
import { actorUsername, handle, jsonResponse, parseLimit } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { asFeedItem, sponsoredPostId, withSponsored } from "@/mocks/stories";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    const actor = actorUsername(request);
    const store = getStore();
    const tab =
      url.searchParams.get("tab") === "for_you" ? "for_you" : "following";
    const page = store.rankedPage(
      actor,
      `feed:${tab}`,
      () => (tab === "for_you" ? store.forYou(actor) : store.feed(actor)),
      url.searchParams.get("cursor"),
      parseLimit(url),
    );
    const sponsoredId =
      tab === "for_you" ? sponsoredPostId(store, actor) : null;
    return jsonResponse({
      ...page,
      items: page.items.map((p) =>
        asFeedItem(p.id === sponsoredId ? withSponsored(p) : p),
      ),
    });
  });
}
