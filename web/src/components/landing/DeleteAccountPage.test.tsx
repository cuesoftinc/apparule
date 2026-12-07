// The public deletion page: reachable without a session, the real paths of the app and the web, and the API's own grace period.
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { ACCOUNT_SECTION } from "@/components/dashboard/settings/settings-nav";
import { DELETE_ACCOUNT_SCREEN, PRIVACY_NOTICE_URL } from "@/lib/support";
import { DeleteAccountPage } from "./DeleteAccountPage";
import { DELETE_PAGE } from "./public-pages-content";

const REPO = resolve(__dirname, "../../../..");
const read = (path: string) => readFileSync(join(REPO, path), "utf8");

const PLACE_OR_MONEY =
  /\b(Nigeria|Nigerian|Lagos|Ghana|Kenya|Africa|African|United States|America|American|United Kingdom|Britain|British|naira|dollars?|pounds?|euros?)\b/i;

describe("Delete Your Apparule Account", () => {
  it("names Apparule and Cuesoft in its one heading", () => {
    render(<DeleteAccountPage />);
    expect(
      screen.getByRole("heading", { level: 1, name: DELETE_PAGE.title }),
    ).toBeInTheDocument();
    expect(document.body.textContent).toContain("Cuesoft Inc.");
  });

  it("shows the app, web and email ways, and links the signed-in delete screen", () => {
    render(<DeleteAccountPage />);
    for (const title of ["In the App", "On the Web", "By Email"])
      expect(screen.getByRole("heading", { name: title })).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Open Delete Account" }),
    ).toHaveAttribute("href", DELETE_ACCOUNT_SCREEN);
    expect(
      screen.getByRole("link", { name: "Read the Privacy Notice" }),
    ).toHaveAttribute("href", PRIVACY_NOTICE_URL);
  });

  it("lists what is deleted beside what is kept", () => {
    render(<DeleteAccountPage />);
    for (const group of [DELETE_PAGE.deleted, DELETE_PAGE.kept]) {
      const list = screen.getByRole("list", { name: group.title });
      expect(within(list).getAllByRole("listitem")).toHaveLength(
        group.facts.length,
      );
    }
  });

  it("gives the grace period the API enforces", () => {
    const grace = read("api/common/internal/service/signin.go").match(
      /const DeletionGrace = (\d+) \* 24 \* time\.Hour/,
    );
    expect(grace, "DeletionGrace in signin.go").not.toBeNull();
    const facts = DELETE_PAGE.next.facts.map((fact) => fact.body).join(" ");
    expect(facts).toContain(`${grace?.[1]} days after you ask`);
  });

  it("names the screens the app and the web really show", () => {
    const arb = read("mobile/flutter/lib/l10n/app_en.arb");
    const tabs = read("mobile/flutter/lib/src/core/ui/tab_bar.dart");
    const pane = read(
      "web/src/components/dashboard/settings/DeleteAccountPane.tsx",
    );
    const [app, web] = DELETE_PAGE.ways;
    expect(tabs).toContain("you(AppIcons.user, 'You')");
    expect(app.steps[0]).toContain("the You tab");
    for (const label of [
      '"settingsTitle": "Settings"',
      '"settingsAccountDataRow": "Account and Data"',
      '"accountDataDelete": "Delete Account"',
      '"deleteAccountDelete": "Delete My Account"',
    ])
      expect(arb).toContain(label);
    expect(arb).toMatch(/"deleteConfirmLead": "[^"]*Type DELETE/);
    expect(
      ACCOUNT_SECTION.items.find((item) => item.pane === "account")?.title,
    ).toBe("Account and Data");
    expect(pane).toContain("Delete My Account");
    expect(pane).toContain('typed.trim() === "DELETE"');
    for (const step of [...app.steps, ...web.steps])
      expect(step).toMatch(/Settings|Account and Data|Delete|Sign in|Open/);
  });

  it("names no country, nationality or currency", () => {
    render(<DeleteAccountPage />);
    expect(document.body.textContent?.match(PLACE_OR_MONEY) ?? null).toBeNull();
  });
});
