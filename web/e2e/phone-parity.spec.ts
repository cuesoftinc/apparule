// Phones keep their phone layouts [7 Dec 2026, C87 brief: "Phones (under
// 744) keep their phone layouts"]. Every profile, settings, moderation and
// under-review page and state at 393 (touch), Light and Dark, is drawn and
// its painted layout (layout-fingerprint.ts) must equal the baseline taken
// from the phone screens as they were before the desktop pass (foundation
// commit 23239183). A footer that rises, a state that moves, an arrow that
// shifts 8 px or a colour that changes fails with the lines that differ.
// UPDATE_PHONE_PARITY=1 rewrites the baseline: only on a ruled phone change.
// Rewritten 8 Dec 2026 at the redesign merge for integration's own phone
// changes since the foundation: the tab bar pill (358 px, centred), the one
// picture grid's square tiles (C86), the apparule.com profile address, the
// Blocked Accounts section and the deletion page's kept-data rows.
// Rewritten 10 Dec 2026 for the ruled phone chrome (R15, R16): the tab bar
// Home, Discover, Measure, Reels, You, and the header's heart and messages.
// Rewritten 10 Dec 2026 for the web component standard (R86 to R90): outline
// secondaries, compact 44 and 36 px buttons, 14 px button text, boxed fields.
// Rewritten 11 Dec 2026 on Linux, where CI runs: the 10 Dec baseline had text
// 2 to 6 px narrower than CI draws, so every key failed in CI and three pages
// wrapped a line differently. Only widths, x positions and those wraps
// changed; the clock's month name is now masked.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { expect, test } from "@playwright/test";
import { compare, fingerprint } from "./layout-fingerprint";
import { openScenario, SCENARIOS } from "./profile-settings-scenarios";
import { holdMockStore } from "./store-lock";

holdMockStore();

const FILE = path.join(__dirname, "baselines", "phone-parity.json");
const UPDATE = process.env.UPDATE_PHONE_PARITY === "1";
const read = (): Record<string, string[]> =>
  existsSync(FILE) ? JSON.parse(readFileSync(FILE, "utf8")) : {};
const baseline = read();

test.use({
  viewport: { width: 393, height: 852 },
  hasTouch: true,
  isMobile: true,
});

test.beforeEach(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

for (const theme of ["light", "dark"] as const) {
  for (const s of SCENARIOS) {
    test(`393 ${theme} ${s.name} keeps the phone layout`, async ({ page }) => {
      await page.addInitScript((t) => {
        window.localStorage.setItem("apparule.theme", t);
      }, theme);
      await openScenario(page, s);
      const lines = await fingerprint(page);
      expect(lines.length, "the fingerprint read nothing").toBeGreaterThan(5);
      const key = `${theme} ${s.name}`;
      if (UPDATE) {
        // one key at a time, so a retried worker never drops the others
        const all = read();
        all[key] = lines;
        const sorted = Object.fromEntries(
          Object.entries(all).sort(([a], [b]) => a.localeCompare(b)),
        );
        writeFileSync(FILE, `${JSON.stringify(sorted, null, 1)}\n`);
        return;
      }
      const want = baseline[key];
      expect(want, `no baseline for ${key}`).toBeDefined();
      const { missing, extra } = compare(want, lines);
      expect(
        { missing, extra },
        `${key}: ${lines.length} lines read, ${missing.length} missing, ${extra.length} extra`,
      ).toEqual({ missing: [], extra: [] });
    });
  }
}
