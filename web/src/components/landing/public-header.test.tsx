// The one public header: every public page wears the landing nav, and the nav,
// its Menu sheet and the footer all lead to /signin (or, for a visitor the
// session restore knows is signed in, to the app). A page that grows its own
// header, or a nav that loses Sign in, fails the build here.
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import { fireEvent, screen, within } from "@testing-library/react";
import { render } from "./test-render";
import { LandingFooter } from "./LandingFooter";
import { LandingNav } from "./LandingNav";

const auth = vi.hoisted(() => ({ status: "signed_out" }));
vi.mock("@/auth/AuthContext", () => ({
  useAuthStatus: () => auth.status,
}));

afterEach(() => {
  auth.status = "signed_out";
});

describe("the shared header's way in", () => {
  it("has a Sign in link to /signin in the bar", () => {
    render(<LandingNav />);
    const bar = screen.getByRole("navigation", { name: "Home" });
    const link = within(bar).getByRole("link", { name: "Sign in" });
    expect(link).toHaveAttribute("href", "/signin");
  });

  it("puts Sign in in the Menu sheet, above Get the App", () => {
    render(<LandingNav />);
    fireEvent.click(screen.getByRole("button", { name: "Menu" }));
    const sheet = screen.getByRole("dialog", { name: "Menu" });
    const sign = within(sheet).getByRole("link", { name: "Sign in" });
    const get = within(sheet).getByRole("link", { name: "Get the App" });
    expect(sign).toHaveAttribute("href", "/signin");
    expect(
      sign.compareDocumentPosition(get) & Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
  });

  it("has a Sign in link to /signin in the footer", () => {
    render(<LandingFooter />);
    const footer = screen.getByRole("contentinfo");
    expect(
      within(footer).getByRole("link", { name: "Sign in" }),
    ).toHaveAttribute("href", "/signin");
  });

  it("offers Open Apparule instead, in the bar, the sheet and the footer, to a signed-in visitor", () => {
    auth.status = "signed_in";
    render(
      <>
        <LandingNav />
        <LandingFooter />
      </>,
    );
    expect(screen.queryByRole("link", { name: "Sign in" })).toBeNull();
    for (const link of screen.getAllByRole("link", { name: "Open Apparule" }))
      expect(link).toHaveAttribute("href", "/dashboard");
    fireEvent.click(screen.getByRole("button", { name: "Menu" }));
    const sheet = screen.getByRole("dialog", { name: "Menu" });
    expect(
      within(sheet).getByRole("link", { name: "Open Apparule" }),
    ).toHaveAttribute("href", "/dashboard");
  });
});

// Every route under src/app is either a public page that shows the shared
// header (through PublicPage, LandingNav, PermalinkNav or LandingPage), or is
// listed here with the reason it has none. A new page fails until it is placed.
const SRC = join(__dirname, "..", "..");
const APP = join(SRC, "app");

const HEADER = /\b(PublicPage|LandingNav|PermalinkNav|LandingPage)\b/;

/** page.tsx (relative to src/app) -> the files that draw its page. */
const PUBLIC_PAGES: Record<string, string[]> = {
  "page.tsx": ["components/landing/LandingPage.tsx"],
  "support/page.tsx": ["components/landing/SupportPage.tsx"],
  "privacy/page.tsx": ["components/landing/PrivacyPage.tsx"],
  "child-safety/page.tsx": ["components/landing/ChildSafetyPage.tsx"],
  "delete-account/page.tsx": ["components/landing/DeleteAccountPage.tsx"],
  "docs/api/page.tsx": ["app/docs/api/page.tsx"],
  "p/[id]/page.tsx": ["app/p/[id]/PostPermalink.tsx"],
  "reels/[id]/page.tsx": ["app/p/[id]/PostPermalink.tsx"],
  "u/[username]/page.tsx": ["app/u/[username]/SharedProfile.tsx"],
};

const EXEMPT: Record<string, string> = {
  "signin/page.tsx": "the sign-in screen itself",
  "ads/paid/page.tsx": "a checkout return card, wordmark only",
  "ads/cancelled/page.tsx": "a checkout return card, wordmark only",
  "orders/paid/page.tsx": "a checkout return card, wordmark only",
  "orders/cancelled/page.tsx": "a checkout return card, wordmark only",
  "auth/callback/page.tsx": "a redirect handoff with no visible page",
  "parent-consent/page.tsx": "a one-purpose consent link, wordmark only",
  "client-copy/page.tsx": "a one-purpose measurement link, wordmark only",
  "client-consent/page.tsx": "a one-purpose consent link, wordmark only",
  "press/[username]/page.tsx": "inside the signed-in shell (its layout)",
  "e/[id]/page.tsx": "redirects to the event inside the app",
  "stories/[username]/page.tsx": "redirects to the profile",
  "[username]/page.tsx": "redirects to the profile",
};

function pages(dir: string, out: string[] = []): string[] {
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) pages(path, out);
    else if (name === "page.tsx") out.push(relative(APP, path));
  }
  return out;
}

describe("public pages use the shared header", () => {
  const routes = pages(APP).filter(
    (page) => !page.startsWith("dashboard/") && !page.startsWith("dev/"),
  );

  it("places every route: public with the header, or exempt with a reason", () => {
    const unplaced = routes.filter(
      (page) => !(page in PUBLIC_PAGES) && !(page in EXEMPT),
    );
    expect(unplaced, "add it to PUBLIC_PAGES or EXEMPT").toEqual([]);
    for (const page of [...Object.keys(PUBLIC_PAGES), ...Object.keys(EXEMPT)])
      expect(routes, `${page} is gone: remove it from the list`).toContain(
        page,
      );
  });

  it.each(Object.entries(PUBLIC_PAGES))(
    "%s draws the shared header",
    (_page, files) => {
      for (const file of files) {
        const source = readFileSync(join(SRC, file), "utf8");
        expect(source, file).toMatch(HEADER);
      }
    },
  );

  it("no public page draws a header of its own", () => {
    for (const files of Object.values(PUBLIC_PAGES))
      for (const file of files)
        expect(readFileSync(join(SRC, file), "utf8"), file).not.toMatch(
          /<header\b|MarketingNav/,
        );
  });
});
