// Mock: GET /api/v1/explore?q&tags&price_band&price_currency&max_turnaround_days&near_me
// (api.md §5 — a band is read in price_currency and matches only posts
// priced in it; a band without a currency filters nothing;
// max_turnaround_days + near_me are the 2026-07-19 filter-chip extension —
// near_me proximity-ranks by designer profile_location vs the caller's).
import { actorUsername, handle, jsonResponse, parseLimit } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() => {
    const url = new URL(request.url);
    const q = url.searchParams.get("q") ?? undefined;
    const tags = url.searchParams.get("tags")?.split(",").filter(Boolean);
    const bandRaw = url.searchParams.get("price_band");
    const priceBand =
      bandRaw === "budget" || bandRaw === "mid" || bandRaw === "premium"
        ? bandRaw
        : undefined;
    const currencyRaw = url.searchParams
      .get("price_currency")
      ?.trim()
      .toUpperCase();
    const priceCurrency =
      currencyRaw && /^[A-Z]{3}$/.test(currencyRaw) ? currencyRaw : undefined;
    const turnaroundRaw = Number(
      url.searchParams.get("max_turnaround_days") ?? "",
    );
    const maxTurnaroundDays =
      Number.isFinite(turnaroundRaw) && turnaroundRaw > 0
        ? Math.floor(turnaroundRaw)
        : undefined;
    const nearRaw = url.searchParams.get("near_me");
    const nearMe = nearRaw === "1" || nearRaw === "true";
    const actor = actorUsername(request);
    const store = getStore();
    // Ranked endpoint — cursor pages come from a frozen rank snapshot
    // ([Decided] ranked pagination), same as /feed. The fingerprint binds
    // the cursor to this endpoint + exact filter set.
    const fingerprint = [
      "explore",
      q ?? "",
      (tags ?? []).join(","),
      priceBand ?? "",
      priceCurrency ?? "",
      maxTurnaroundDays ?? "",
      nearMe ? "1" : "",
    ].join("|");
    return jsonResponse(
      store.rankedPage(
        actor,
        fingerprint,
        () =>
          store.explore(
            actor,
            q,
            tags,
            priceBand,
            maxTurnaroundDays,
            nearMe,
            priceCurrency,
          ),
        url.searchParams.get("cursor"),
        parseLimit(url),
      ),
    );
  });
}
