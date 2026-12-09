// @vitest-environment node
// The tablet rules (744 to 1023), pinned at the source so one shared rule
// serves every screen (9 Dec 2026 tablet pass): one picture grid column rule
// (C86), one sheet card width (540 to 580), one stream column (C121, the web's
// 630 card width), one post layout under 1024, the rail centred on the window
// with circle items. Browser lock: e2e/tablet-widths.spec.ts at 744, 834,
// 1023, 1024 and 1280. The web's tablet band starts at 744, the iPad portrait
// width, for every screen (C84, breakpoints.test.ts); a 600 to 743 window
// keeps the phone layouts.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = join(__dirname, "..");
const read = (path: string) => readFileSync(join(SRC, path), "utf8");

describe("one picture grid column rule", () => {
  const rule = read("components/ui/GridTile.tsx");
  it("minimum 150 px tiles from 744, three columns on a phone", () => {
    expect(rule).toContain(
      'PICTURE_COLUMNS =\n  "grid-cols-3 md:grid-cols-[repeat(auto-fill,minmax(150px,1fr))]"',
    );
  });
  it("Discover and the profile grid both use it and no other column count", () => {
    for (const file of [
      "components/dashboard/explore/ExploreView.tsx",
      "components/dashboard/profile/ProfileGrid.tsx",
    ]) {
      const text = read(file);
      expect(text, file).toContain("${PICTURE_GRID} ${PICTURE_COLUMNS}");
      expect(text, file).not.toMatch(/PICTURE_GRID\} grid-cols/);
    }
  });
});

describe("one sheet card width", () => {
  const sheet = read("components/ui/Sheet.tsx");
  const css = read("app/globals.css");
  it("is 540 at 744 growing to 580 by 834", () => {
    expect(css).toContain("--sheet-card-w: clamp(540px,");
    expect(css).toContain("580px)");
  });
  it("every card size takes it from md and keeps its own width from lg", () => {
    const sizes = sheet.slice(
      sheet.indexOf("const SIZE_CLASSES"),
      sheet.indexOf("export function Sheet("),
    );
    for (const key of ["default", "narrow", "compact", "filters"]) {
      expect(sizes).toMatch(
        new RegExp(`${key}: "md:w-\\[var\\(--sheet-card-w\\)\\] lg:w-`),
      );
    }
  });
  it("the story viewer carries no rail, so its dialogs centre on the window", () => {
    expect(css).toContain('[data-testid="story-viewer"]');
  });
});

describe("streams are one centred card column", () => {
  it("the scaffold names the 630 column and its bleed", () => {
    const scaffold = read("components/dashboard/page-scaffold.tsx");
    expect(scaffold).toContain(
      'STREAM_COLUMN = "md:mx-auto md:w-full md:max-w-[630px]"',
    );
    expect(scaffold).toContain("min(662px,calc(100%+2rem))");
  });
  it("notifications and the single-pane Messages use it", () => {
    expect(
      read("components/dashboard/notifications/NotificationsView.tsx"),
    ).toContain("STREAM_BLEED");
    const messages = read("components/dashboard/messages/messages-frame.ts");
    expect(messages).toContain("md:max-w-[630px]");
    expect(read("components/dashboard/messages/MessagesLayout.tsx")).toContain(
      "MESSAGES_SINGLE_PANE",
    );
  });
});

describe("one post layout under 1024", () => {
  const detail = read("components/dashboard/post/PostDetailView.tsx");
  it("the permalink splits into media and detail from 1024, like the dialog", () => {
    expect(detail).toContain(
      'media: "lg:col-start-1 lg:row-start-1 lg:row-span-4"',
    );
    expect(detail).not.toMatch(
      /PLACE[\s\S]{0,80}page: \{[\s\S]{0,200}"md:col-start/,
    );
    expect(detail).not.toContain(
      "md:max-[1023px]:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]",
    );
  });
  it("the tablet dialog is the card width, 630 at most", () => {
    expect(read("components/dashboard/post/PostDialog.tsx")).toContain(
      "md:w-[min(630px,calc(100vw-136px))]",
    );
  });
});

describe("the rail", () => {
  const rail = read("components/ui/NavRail.tsx");
  it("items are fully rounded and the group sits in the middle of three rows", () => {
    expect(rail).toContain("h-12 w-full items-center gap-4 rounded-pill");
    expect(rail).toContain(
      "grid-rows-[minmax(auto,1fr)_auto_minmax(auto,1fr)]",
    );
  });
  it("a tap on the mark opens the labels on touch", () => {
    expect(rail).toContain('aria-label="Show labels"');
  });
  it("Create takeovers carry no rail", () => {
    expect(read("components/dashboard/DashboardShell.tsx")).toContain(
      "TAKEOVER_ROUTES",
    );
  });
});

describe("settings forms", () => {
  it("are capped at 528 from 744", () => {
    expect(read("components/dashboard/settings/PaneParts.tsx")).toContain(
      'PANE_FORM = "md:max-w-[528px]"',
    );
  });
});
