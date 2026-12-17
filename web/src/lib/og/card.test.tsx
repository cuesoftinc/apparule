// @vitest-environment node
import { describe, expect, it } from "vitest";
import { renderCard as drawCard } from "./card";

describe("the link card", () => {
  it("is cached for a minute at most and never served stale, so a look that went private stops showing at once", async () => {
    const card = await drawCard({ label: "Look", title: "Atelier Zainab" });
    const cache = card.headers.get("cache-control") ?? "";
    expect(cache).toMatch(/max-age=60/);
    expect(cache).toMatch(/s-maxage=60/);
    expect(cache).not.toMatch(/stale-while-revalidate/);
    expect(card.status).toBe(200);
  });
});
