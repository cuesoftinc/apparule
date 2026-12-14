// One support destination: every support or contact link in the web and the mobile app is the support page, never a 404 or another site.
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, expect, it, vi } from "vitest";
import { FOOTER } from "@/components/landing/landing-content";
import { SUPPORT_HREF } from "@/components/dashboard/settings/settings-nav";
import { HELP_HREF } from "@/components/dashboard/vault/MeasurementsPanel";
import { SUPPORT_URL } from "@/controllers/use-payout-account";
import { screen, within } from "@testing-library/react";
import { render } from "@/components/landing/test-render";
import { PublicPage } from "@/components/landing/PublicPage";
import {
  APP_SUPPORT_URL,
  CHILD_SAFETY_PATH,
  DELETE_ACCOUNT_PATH,
  SUPPORT_PATH,
  supportUrl,
} from "./support";
import { COMMERCIAL_URL } from "@/lib/site";

const REPO = resolve(__dirname, "../../..");

// A quoted address or site path that names support or contact, or the Cuesoft client portfolio.
// The estate list of llms.txt names the client portfolio as itself, not as support.

// Any address on the Cuesoft privacy or terms sites.

describe("the support link", () => {
  it("is the support page on every surface of the web", () => {
    const help = FOOTER.columns.find((column) => column.heading === "Help");
    const link = (label: string) =>
      help?.links.find((entry) => entry.label === label)?.href;
    expect(link("Contact us")).toBe(SUPPORT_PATH);
    expect(link("Delete my account")).toBe(DELETE_ACCOUNT_PATH);
    expect(link("Child safety")).toBe(CHILD_SAFETY_PATH);
    expect(SUPPORT_HREF).toBe(SUPPORT_PATH);
    expect(HELP_HREF).toBe(SUPPORT_PATH);
    expect(SUPPORT_URL).toBe(SUPPORT_PATH);
  });

  it("is the production host's support page for the app and the store listings", () => {
    expect(APP_SUPPORT_URL).toBe("https://apparule.com/support");
    const dart = readFileSync(
      join(REPO, "mobile/flutter/lib/src/core/support_link.dart"),
      "utf8",
    );
    expect(dart).toContain(
      "const String kSupportUrl = '$kPublicOrigin" + SUPPORT_PATH + "';",
    );
    // the app's one public origin is the production host
    expect(
      readFileSync(
        join(REPO, "mobile/flutter/lib/src/core/public_origin.dart"),
        "utf8",
      ),
    ).toContain(
      `const String kPublicHost = '${new URL(COMMERCIAL_URL).host}';`,
    );
  });

  it("follows the deployment's own host", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    expect(supportUrl()).toBe("https://apparule.com/support");
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    expect(supportUrl()).toBe("https://apparule.cuesoft.io/support");
    vi.unstubAllEnvs();
  });

  it("leads the footer anchors of a public page back to the home page", () => {
    render(
      <PublicPage>
        <p>Body</p>
      </PublicPage>,
    );
    const footer = screen.getByRole("contentinfo");
    const anchors = within(footer)
      .getAllByRole("link")
      .map((a) => a.getAttribute("href") ?? "")
      .filter(
        (href) => href.includes("#") && !href.startsWith("/child-safety"),
      );
    expect(anchors.length).toBeGreaterThan(3);
    for (const href of anchors) expect(href).toMatch(/^\/#/);
  });
});
