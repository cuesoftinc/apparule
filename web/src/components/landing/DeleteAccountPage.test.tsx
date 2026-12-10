// The public deletion page: reachable without a session, the real paths of
// the app and the web read from their own sources, every promise held to the
// code that keeps it, and only what is deleted wearing the check.
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { ACCOUNT_SECTION } from "@/components/dashboard/settings/settings-nav";
import { DELETED, KEPT } from "@/lib/account-deletion";
import { safeReturnPath } from "@/lib/return-path";
import { DELETE_ACCOUNT_SCREEN, PRIVACY_NOTICE_URL } from "@/lib/support";
import { DeleteAccountPage } from "./DeleteAccountPage";
import { DELETE_PAGE } from "./public-pages-content";

const REPO = resolve(__dirname, "../../../..");
const read = (path: string) => readFileSync(join(REPO, path), "utf8");

const PLACE_OR_MONEY =
  /\b(Nigeria|Nigerian|Lagos|Ghana|Kenya|Africa|African|United States|America|American|United Kingdom|Britain|British|naira|dollars?|pounds?|euros?)\b/i;

/** One string of app_en.arb, by key. */
function arb(key: string): string {
  const value = read("mobile/flutter/lib/l10n/app_en.arb").match(
    new RegExp(`"${key}": "([^"]*)"`),
  )?.[1];
  expect(value, `app_en.arb ${key}`).toBeDefined();
  return value ?? "";
}

/** The first capture of a pattern in a web or app source file. */
function source(path: string, pattern: RegExp): string {
  const value = read(path).match(pattern)?.[1];
  expect(value, `${path} ${pattern}`).toBeDefined();
  return value ?? "";
}

// a line's last two words are bound by a no-break space (unorphan)
const text = () => (document.body.textContent ?? "").replace(/\u00a0/g, " ");

describe("Delete Your Apparule Account", () => {
  it("names Apparule and Cuesoft in its one heading", () => {
    render(<DeleteAccountPage />);
    expect(
      screen.getByRole("heading", { level: 1, name: DELETE_PAGE.title }),
    ).toBeInTheDocument();
    expect(text()).toContain("Cuesoft Inc.");
  });

  it("shows the app, web and email ways, each with the steps it lists", () => {
    render(<DeleteAccountPage />);
    for (const way of DELETE_PAGE.ways) {
      const card = screen
        .getByRole("heading", { name: way.title })
        .closest("article");
      expect(card, way.title).not.toBeNull();
      const items = card
        ? within(card)
            .queryAllByRole("listitem")
            .map((li) =>
              li.textContent?.replace(/^\d+/, "").replace(/\u00a0/g, " "),
            )
        : [];
      expect(items).toEqual(way.steps);
    }
  });

  it("gives the app's own path, read from the app's strings", () => {
    source(
      "mobile/flutter/lib/src/core/ui/tab_bar.dart",
      /AppTab\.you => l10n\.(uiANavYou),/,
    );
    const tab = arb("uiANavYou");
    const settings = arb("settingsTitle");
    const accountData = arb("settingsAccountDataRow");
    const row = arb("accountDataDelete");
    const confirm = arb("deleteAccountDelete");
    const typed = arb("deleteConfirmLead").match(/Type (\S+) below/)?.[1];
    expect(DELETE_PAGE.ways[0].steps).toEqual([
      `Open Apparule and go to the ${tab} tab.`,
      `Tap ${settings}, then ${accountData}.`,
      `Tap ${row}, then ${confirm}.`,
      `Type ${typed} and tap ${confirm}.`,
    ]);
  });

  it("gives the web's own path, read from the web's screens", () => {
    const settings = source(
      "web/src/components/ui/NavRail.tsx",
      /label: N_\("(Settings)"\)/,
    );
    const accountData = ACCOUNT_SECTION.items.find(
      (item) => item.pane === "account",
    )?.title;
    const row = source(
      "web/src/components/dashboard/settings/AccountDataPane.tsx",
      /title=\{t\("(Delete Account)"\)\}/,
    );
    const pane = read(
      "web/src/components/dashboard/settings/DeleteAccountPane.tsx",
    );
    const typed = source(
      "web/src/components/dashboard/settings/DeleteAccountPane.tsx",
      /typed\.trim\(\) === "([A-Z]+)"/,
    );
    const confirm = "Delete My Account";
    expect(pane.match(/t\("Delete My Account"\)/g)).toHaveLength(2);
    expect(DELETE_PAGE.ways[1].steps).toEqual([
      "Sign in to Apparule on this site.",
      `Open ${settings}, then ${accountData}.`,
      `Choose ${row}, then ${confirm}.`,
      `Type ${typed} and choose ${confirm}.`,
    ]);
  });

  it("opens the Delete Account pane after sign-in", () => {
    render(<DeleteAccountPage />);
    const href =
      screen
        .getByRole("link", { name: "Open Delete Account" })
        .getAttribute("href") ?? "";
    const url = new URL(href, "https://apparule.test");
    expect(url.pathname).toBe("/signin");
    expect(safeReturnPath(url.searchParams.get("redirectTo"))).toBe(
      DELETE_ACCOUNT_SCREEN,
    );
    expect(() =>
      read(`web/src/app${DELETE_ACCOUNT_SCREEN}/page.tsx`),
    ).not.toThrow();
    expect(
      screen.getByRole("link", { name: "Read the Privacy Notice" }),
    ).toHaveAttribute("href", PRIVACY_NOTICE_URL);
  });

  // Each promise the page makes, beside the code that keeps it.
  const PROMISES: [string, string, RegExp][] = [
    [
      "Your account is deleted 30 days after you ask.",
      "api/common/internal/service/signin.go",
      /const DeletionGrace = 30 \* 24 \* time\.Hour/,
    ],
    [
      "Signing in before then cancels the deletion.",
      "api/common/internal/service/signin.go",
      /repository\.CancelDeletion\(/,
    ],
    [
      "You can’t delete your account while an order is open or a payout is pending.",
      "api/common/internal/repository/accounts.go",
      /status NOT IN \('delivered', 'refunded', 'declined', 'cancelled'\)\)\s+OR EXISTS \(SELECT 1 FROM payout p[^`]*p\.state = 'pending'/,
    ],
    [
      "A report about your account or what you posted doesn’t delay the deletion.",
      "api/common/internal/service/account_deletion_integration_test.go",
      /func TestAReportedAccountIsPurgedOnTimeAndItsReportsKeepWhatTheyNeed/,
    ],
    [
      "the report keeps your name, what it names and the copies it holds as evidence for no more than 30 days from the report",
      "api/common/internal/repository/report_subjects.go",
      /r\.created_at <= now\(\) - make_interval\(days => \$1\)[^`]*`, EvidenceHoldDays\)/,
    ],
    [
      "then stays without them",
      "api/common/internal/repository/report_subjects.go",
      /UPDATE report r SET subject_preview = '\{"text": ""\}'\s+WHERE r\.subject_erased/,
    ],
    [
      "we also end Apparule’s access to your Apple ID",
      "api/common/internal/sweep/sweep.go",
      /s\.Services\.RevokeAppleOnPurge\(ctx, d\.id, d\.sealed\)/,
    ],
    [
      `choose ${arb("accountDataDownload")} in ${arb("settingsAccountDataRow")}`,
      "api/common/internal/service/accounts.go",
      /func \(s \*Services\) ExportData\(/,
    ],
    [
      `Email ${"hello@cuesoft.io"} from the address you sign in with`,
      "web/src/lib/support.ts",
      /SUPPORT_EMAIL = "hello@cuesoft\.io"/,
    ],
  ];

  it.each(PROMISES)("says %j, which the code keeps", (phrase, path, code) => {
    render(<DeleteAccountPage />);
    expect(text()).toContain(phrase);
    expect(read(path)).toMatch(code);
  });

  it("checks only what is deleted; the rules and what is kept wear the neutral mark", () => {
    render(<DeleteAccountPage />);
    const marks = (name: string) =>
      within(screen.getByRole("list", { name }))
        .getAllByRole("listitem")
        .map((li) =>
          li.querySelector("[data-mark]")?.getAttribute("data-mark"),
        );
    expect(marks(DELETE_PAGE.deleted.title)).toEqual(
      DELETE_PAGE.deleted.facts.map(() => "check"),
    );
    expect(marks(DELETE_PAGE.kept.title)).toEqual(
      DELETE_PAGE.kept.facts.map(() => "neutral"),
    );
    expect(marks(DELETE_PAGE.next.title)).toEqual(
      DELETE_PAGE.next.facts.map(() => "neutral"),
    );
  });

  it("says every line of what is deleted and kept, in the shared words", () => {
    render(<DeleteAccountPage />);
    for (const fact of [...Object.values(DELETED), ...Object.values(KEPT)]) {
      expect(text()).toContain(fact.title);
      expect(text()).toContain(fact.body);
    }
  });

  it("names no country, nationality or currency", () => {
    render(<DeleteAccountPage />);
    expect(text().match(PLACE_OR_MONEY) ?? null).toBeNull();
  });
});
