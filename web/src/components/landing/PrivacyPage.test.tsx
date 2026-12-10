// The public privacy section: reachable without a session, its figures read
// from the code that keeps them, its wording the Privacy Notice's own, and
// every link going where it says.
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { DELETION_GRACE_DAYS } from "@/lib/account-deletion";
import {
  DELETE_ACCOUNT_PATH,
  PRIVACY_NOTICE_URL,
  PRIVACY_PATH,
  SUPPORT_EMAIL,
} from "@/lib/support";
import { FOOTER } from "./landing-content";
import { PrivacyPage } from "./PrivacyPage";
import { PHOTO_RETENTION_DAYS, PRIVACY_PAGE } from "./public-pages-content";

const REPO = resolve(__dirname, "../../../..");
const read = (path: string) => readFileSync(join(REPO, path), "utf8");

const PLACE_OR_MONEY =
  /\b(Nigeria|Nigerian|Lagos|Ghana|Kenya|Africa|African|United States|America|American|United Kingdom|Britain|British|naira|dollars?|pounds?|euros?)\b/i;

// a line's last two words are bound by a no-break space (unorphan)
const text = () =>
  (document.body.textContent ?? "").replace(/ /g, " ").toLowerCase();

/** Phrases copied from privacy.cuesoft.io/apparule, lower-cased: the page keeps them word for word. */
const NOTICE_PHRASES = [
  "the photos of a saved capture are deleted 30 days after you save it",
  "measurements stay until you delete them or your account",
  "a capture you do not save, or one that fails, is deleted with its photos within 24 hours",
  "deleted files remain in our storage provider’s recovery copy for up to 7 more days",
  "they receive a fixed copy of the measurements you attach to that order, never your photos",
  "builds a text of your latest measurements that you paste wherever you choose",
  "apparule sends it nowhere itself",
  "your vault is private",
  "we ask for your explicit consent before your first capture",
  "use them only to measure you",
  "is off unless you switch it on, and you can switch it off at any time, after which what you gave is removed from our training data",
  "we answer within one month",
  "never your date of birth",
];

describe("Apparule Privacy", () => {
  it("names Apparule and Cuesoft in its one heading", () => {
    render(<PrivacyPage />);
    expect(
      screen.getByRole("heading", { level: 1, name: PRIVACY_PAGE.title }),
    ).toBeInTheDocument();
    expect(text()).toContain("cuesoft inc.");
  });

  it("answers what is collected, who sees a snapshot, the retention and the rights", () => {
    render(<PrivacyPage />);
    for (const name of [
      PRIVACY_PAGE.collected.title,
      PRIVACY_PAGE.photos.sees.title,
      PRIVACY_PAGE.photos.retention.title,
      PRIVACY_PAGE.rights.title,
    ]) {
      expect(screen.getByRole("heading", { name })).toBeInTheDocument();
    }
  });

  it("keeps the notice's own wording for what it promises", () => {
    render(<PrivacyPage />);
    const page = text();
    for (const phrase of NOTICE_PHRASES) expect(page, phrase).toContain(phrase);
  });

  it("states the photo retention the API keeps", () => {
    const api = read("api/common/internal/service/vault.go");
    expect(api).toMatch(
      new RegExp(
        `const CaptureRetention = ${PHOTO_RETENTION_DAYS} \\* 24 \\* time\\.Hour`,
      ),
    );
    render(<PrivacyPage />);
    expect(text()).toContain(
      `deleted ${PHOTO_RETENTION_DAYS} days after you save it`,
    );
    expect(text()).toContain(
      `the account is deleted ${DELETION_GRACE_DAYS} days after you ask`,
    );
  });

  it("links the full notice, its rights and contact sections, the deletion page and the email", () => {
    render(<PrivacyPage />);
    const href = (name: string | RegExp) =>
      screen.getByRole("link", { name }).getAttribute("href");
    expect(href(PRIVACY_PAGE.notice.title)).toBe(PRIVACY_NOTICE_URL);
    expect(href(/^Your Rights in the Notice/)).toBe(
      `${PRIVACY_NOTICE_URL}#your-rights-in-apparule`,
    );
    expect(href(/^Complaints, Terms and Contact/)).toBe(
      `${PRIVACY_NOTICE_URL}#complaints-terms-and-contact`,
    );
    expect(href(/^Delete Your Account/)).toBe(DELETE_ACCOUNT_PATH);
    expect(href(SUPPORT_EMAIL)).toBe(`mailto:${SUPPORT_EMAIL}`);
  });

  it("points only at anchors the notice has", () => {
    const anchors = PRIVACY_PAGE.rights.links
      .map((l) => ("href" in l ? l.href : undefined))
      .filter((h): h is string => !!h?.startsWith(PRIVACY_NOTICE_URL));
    expect(anchors.length).toBe(2);
    for (const a of anchors) expect(a).toMatch(/#[a-z0-9-]+$/);
  });

  it("names no country, nationality or currency", () => {
    render(<PrivacyPage />);
    expect(text()).not.toMatch(PLACE_OR_MONEY);
  });

  it("is linked from the landing footer", () => {
    const links = FOOTER.columns.flatMap((c) =>
      c.links.map((l) => ({ label: l.label, href: l.href as string })),
    );
    expect(links).toContainEqual({
      label: "Photos and privacy",
      href: PRIVACY_PATH,
    });
  });
});
