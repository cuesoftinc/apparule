// @vitest-environment node
// A tapped Reel opens that Reel. Every open goes through reelHref; a bare
// "/dashboard/reels" outside the nav opens the feed instead (the profile tile
// did), and a hand-built `/reels/${id}` skips the player's lead.
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";
import { reelHref } from "./reel-links";

const ROOT = join(__dirname, "..");

function sources(dir = ROOT): string[] {
  const out: string[] = [];
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) {
      if (name !== "mock") out.push(...sources(path));
    } else if (/\.tsx?$/.test(name) && !/\.test\.tsx?$/.test(name))
      out.push(path);
  }
  return out;
}

/** The nav and the route itself name the bare feed; nothing else may. */
const FEED_OWNERS = new Set([
  "components/ui/NavRail.tsx",
  "components/dashboard/PhoneChrome.tsx",
  "components/dashboard/phone-tab-roots.ts",
  "components/dashboard/DashboardShell.tsx",
  "app/dashboard/reels/page.tsx",
  "lib/reel-links.ts",
]);

describe("opening a Reel", () => {
  it("names the Reel in the player's address", () => {
    expect(reelHref("r 1")).toBe("/dashboard/reels?reel=r%201");
  });

  it("goes through reelHref everywhere", () => {
    const found: string[] = [];
    for (const path of sources()) {
      const rel = relative(ROOT, path);
      const text = readFileSync(path, "utf8");
      if (!FEED_OWNERS.has(rel) && /["'`]\/dashboard\/reels["'`?]/.test(text))
        found.push(`${rel}: the bare Reels feed`);
      if (rel !== "lib/reel-links.ts" && /`\/reels\/\$\{/.test(text))
        found.push(`${rel}: a hand-built /reels/ link`);
    }
    expect(found).toEqual([]);
  });
});
