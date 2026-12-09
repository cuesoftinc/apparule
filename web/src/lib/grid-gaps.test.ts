// @vitest-environment node
import { readFileSync, readdirSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * Every Tailwind grid keeps one gap across and down. A class string with
 * `grid` and different `gap-x-*` and `gap-y-*` sets (or only one of them)
 * fails, unless its file is listed here with the reason the two differ.
 */
const UNEQUAL_ON_PURPOSE: Record<string, string> = {
  "src/components/ads/BudgetStep.tsx":
    "a pair of form fields side by side, not tiles",
  "src/components/ads/AudienceStep.tsx":
    "a pair of form fields side by side, not tiles",
  "src/components/ui/DateInput.tsx":
    "calendar day cells centred in equal columns, rows set by the date picker",
  "src/components/live/LiveSummaryScreen.tsx":
    "stat blocks: a figure over a caption, rows apart",
  "src/components/dashboard/post/PostDetailView.tsx":
    "the page's media and details columns, not a tile grid",
  "src/components/dashboard/vault/VaultView.tsx":
    "the page's two columns, not a tile grid",
  "src/components/dashboard/vault/VaultSkeleton.tsx":
    "the loading frame of the vault's two columns, not a tile grid",
  "src/components/dashboard/studio/clients/ClientDetailView.tsx":
    "the client page's two columns and their loading frame, not a tile grid",
  "src/components/landing/LandingFooter.tsx": "footer link columns",
  "src/components/dashboard/vault/BodyPanel.tsx":
    "the 3D preview card beside its figures at 744 to 899, not a tile grid",
  "src/components/create/CreatorPage.tsx":
    "a creator form's picture and fields columns, not a tile grid",
  "src/components/ads/AdsPage.tsx":
    "the console's body and aside columns, not a tile grid",
  "src/components/ads/NewCampaignShell.tsx":
    "the step list beside the step column, not a tile grid",
  "src/components/ads/ReceiptRow.tsx": "a table row's cells, one row high",
  "src/components/dashboard/explore/ExploreView.tsx":
    "designer result rows two or three across, each row ruled by its own padding",
  "src/components/dashboard/safety/UnderReviewView.tsx":
    "the status page's two columns and their loading frame, not a tile grid",
  "src/components/landing/NavMenu.tsx":
    "menu rows read down two columns, each row carries its own hairline",
  "src/components/landing/open-source/ArchitectureDiagram.tsx":
    "the connections list read as rows in two columns, not tiles",
  "src/components/landing/open-source/DevelopersSection.tsx":
    "link rows in two columns on tablets, not tiles",
  "src/components/live/HostInvitesScreen.tsx":
    "the invite form beside the sent list, two columns, not a tile grid",
  "src/components/live/EventsScreen.tsx":
    "event rows two across, each row ruled by its own padding",
  "src/components/live/FashionWeeksScreen.tsx":
    "a one-row card shelf whose extra rows collapse to 0, and event rows two across",
  "src/components/ui/ProfileHeader.tsx":
    "the avatar column beside the name and stats column, not a tile grid",
};

const SRC = join(process.cwd(), "src");

function sourceFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return sourceFiles(path);
    return /\.tsx?$/.test(entry.name) && !/\.test\.tsx?$/.test(entry.name)
      ? [path]
      : [];
  });
}

/** The class strings in [source] that declare a grid, with their gap tokens. */
function grids(source: string) {
  const found: { classes: string; across: string[]; down: string[] }[] = [];
  for (const m of source.matchAll(/"([^"\n]*)"|`([^`]*)`/g)) {
    const classes = m[1] ?? m[2] ?? "";
    const tokens = classes.split(/\s+/);
    if (!tokens.some((t) => /^(?:[\w[\]:()-]+:)?(?:inline-)?grid$/.test(t))) {
      continue;
    }
    found.push({
      classes,
      across: tokens.filter((t) => /(^|:)gap-x-/.test(t)).sort(),
      down: tokens
        .filter((t) => /(^|:)gap-y-/.test(t))
        .map((t) => t.replace("gap-y-", "gap-x-"))
        .sort(),
    });
  }
  return found;
}

/** The grids in [source] whose across and down gaps differ. */
function unequal(source: string) {
  return grids(source).filter((g) => g.across.join(" ") !== g.down.join(" "));
}

describe("grid gaps", () => {
  it("flags a grid with a gap on one axis only", () => {
    expect(unequal(`const a = "grid grid-cols-3 gap-y-4";`)).toHaveLength(1);
  });

  it("flags a grid with different gaps across and down", () => {
    expect(
      unequal(`const a = "grid grid-cols-3 gap-x-2 gap-y-4";`),
    ).toHaveLength(1);
  });

  it("passes a grid with one gap and one with equal axis gaps", () => {
    expect(unequal(`const a = "grid grid-cols-3 gap-2";`)).toHaveLength(0);
    expect(
      unequal(`const a = "grid grid-cols-3 gap-x-2 gap-y-2";`),
    ).toHaveLength(0);
  });

  it("passes a flex-wrap row, which is not a grid", () => {
    expect(unequal(`const a = "flex flex-wrap gap-x-2 gap-y-5";`)).toHaveLength(
      0,
    );
  });

  it("holds for every grid in src", () => {
    let read = 0;
    const offenders: string[] = [];
    for (const file of sourceFiles(SRC)) {
      const path = relative(process.cwd(), file);
      const found = grids(readFileSync(file, "utf8"));
      read += found.length;
      if (path in UNEQUAL_ON_PURPOSE) continue;
      for (const g of unequal(readFileSync(file, "utf8"))) {
        offenders.push(`${path}: ${g.classes}`);
      }
    }
    expect(read).toBeGreaterThan(20);
    expect(offenders).toEqual([]);
  });

  it("lists only files that still have an unequal grid", () => {
    const stale = Object.keys(UNEQUAL_ON_PURPOSE).filter(
      (path) =>
        unequal(readFileSync(join(process.cwd(), path), "utf8")).length === 0,
    );
    expect(stale).toEqual([]);
  });
});
