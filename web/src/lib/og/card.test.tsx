// @vitest-environment node
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { WORDMARK_DATA_URL } from "./wordmark";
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

  it("keeps the inlined wordmark equal to public/brand/wordmark-dark.svg, and never reads public/ at run time", () => {
    const file = readFileSync(
      join(__dirname, "..", "..", "..", "public", "brand", "wordmark-dark.svg"),
    );
    expect(WORDMARK_DATA_URL).toBe(
      `data:image/svg+xml;base64,${file.toString("base64")}`,
    );
    const source = readFileSync(join(__dirname, "card.tsx"), "utf8");
    expect(source).not.toMatch(/node:fs|readFile|process\.cwd/);
  });
});
