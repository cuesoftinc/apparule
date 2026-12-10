// One support destination: every support or contact link in the web and the mobile app is the support page, never a 404 or another site.
import { readFileSync, readdirSync } from "node:fs";
import { join, relative, resolve } from "node:path";
import { describe, expect, it, vi } from "vitest";
import { FOOTER } from "@/components/landing/landing-content";
import { SUPPORT_HREF } from "@/components/dashboard/settings/settings-nav";
import { HELP_HREF } from "@/components/dashboard/vault/MeasurementsPanel";
import { SUPPORT_URL } from "@/controllers/use-payout-account";
import { render, screen, within } from "@testing-library/react";
import { PublicPage } from "@/components/landing/PublicPage";
import {
  APP_SUPPORT_URL,
  CHILD_SAFETY_PATH,
  DELETE_ACCOUNT_PATH,
  PRIVACY_NOTICE_URL,
  SUPPORT_PATH,
  TERMS_URL,
  supportUrl,
  telHref,
} from "./support";

const REPO = resolve(__dirname, "../../..");
const ROOTS = [
  { dir: join(REPO, "web/src"), ext: /\.(ts|tsx)$/ },
  { dir: join(REPO, "mobile/flutter/lib"), ext: /\.dart$/ },
];

// A quoted address or site path that names support or contact, or the Cuesoft client portfolio.
const SUPPORT_LIKE =
  /["'`]((?:https?:\/\/|\/)[^"'`\s]*?(?:support|contact|clients\.cuesoft\.io)[^"'`\s]*)["'`]/g;
const ALLOWED = new Set([SUPPORT_PATH, APP_SUPPORT_URL]);
// The estate list of llms.txt names the client portfolio as itself, not as support.
const ESTATE_LINE = 'const CLIENTS_URL = "https://clients.cuesoft.io";';

function sources(dir: string, ext: RegExp): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory())
      return entry.name === "generated" ? [] : sources(path, ext);
    return ext.test(entry.name) &&
      !/(\.test\.|_test\.dart$|\.g\.dart$)/.test(entry.name)
      ? [path]
      : [];
  });
}

function strayLinks(
  pattern: RegExp = SUPPORT_LIKE,
  allowed: Set<string> = ALLOWED,
): string[] {
  const found: string[] = [];
  let read = 0;
  for (const { dir, ext } of ROOTS) {
    for (const file of sources(dir, ext)) {
      read++;
      const lines = readFileSync(file, "utf8").split("\n");
      lines.forEach((line, index) => {
        if (line.trim() === ESTATE_LINE) return;
        for (const [, link] of line.matchAll(pattern)) {
          if (!allowed.has(link))
            found.push(`${relative(REPO, file)}:${index + 1} ${link}`);
        }
      });
    }
  }
  expect(read, "source files read").toBeGreaterThan(500);
  return found;
}

// Any address on the Cuesoft privacy or terms sites.
const LEGAL_LIKE = /(https?:\/\/(?:privacy|terms)\.cuesoft\.io[^"'`\s)]*)/g;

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

  it("is the production site's support page for the app and the store listings", () => {
    expect(APP_SUPPORT_URL).toBe("https://apparule.com/support");
    const dart = readFileSync(
      join(REPO, "mobile/flutter/lib/src/core/support_link.dart"),
      "utf8",
    );
    expect(dart).toContain(`const String kSupportUrl = '${APP_SUPPORT_URL}';`);
  });

  it("follows the deployment's own host", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    expect(supportUrl()).toBe("https://apparule.com/support");
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    expect(supportUrl()).toBe("https://apparule.cuesoft.io/support");
    vi.unstubAllEnvs();
  });

  it("is the only support or contact address in the web and the app sources", () => {
    expect(strayLinks()).toEqual([]);
  });

  it("names only the Apparule privacy notice and terms on the web and in the app", () => {
    expect(PRIVACY_NOTICE_URL).toBe("https://privacy.cuesoft.io/apparule/");
    expect(TERMS_URL).toBe("https://terms.cuesoft.io/apparule/");
    expect(
      strayLinks(LEGAL_LIKE, new Set([PRIVACY_NOTICE_URL, TERMS_URL])),
    ).toEqual([]);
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
      .filter((href) => href.includes("#"));
    expect(anchors.length).toBeGreaterThan(3);
    for (const href of anchors) expect(href).toMatch(/^\/#/);
  });

  it("dials the printed number", () => {
    expect(telHref("+1 302 670 7551")).toBe("tel:+13026707551");
  });
});
