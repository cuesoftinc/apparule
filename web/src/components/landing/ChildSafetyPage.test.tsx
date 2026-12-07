// The child safety standards page: what Google Play's Child Safety Standards ask a published page to hold.
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { SUPPORT_EMAIL } from "@/lib/support";
import { ChildSafetyPage } from "./ChildSafetyPage";
import { CHILD_SAFETY_PAGE } from "./public-pages-content";

const REPO = resolve(__dirname, "../../../..");
const read = (path: string) => readFileSync(join(REPO, path), "utf8");

const PLACE_OR_MONEY =
  /\b(Nigeria|Nigerian|Lagos|Ghana|Kenya|Africa|African|United States|America|American|United Kingdom|Britain|British|naira|dollars?|pounds?|euros?)\b/i;

// The developer name on the Google Play listing (Play Console account "Cuesoft").
const PLAY_DEVELOPER = "Cuesoft";

const SECTIONS = [
  ["our-standards", "Our Standards"],
  ["who-can-use-apparule", "Who Can Use Apparule"],
  ["how-to-report", "How to Report in the App"],
  ["what-we-do-with-reports", "What We Do with Reports"],
  ["contact", "Contact"],
] as const;

describe("Apparule Child Safety Standards", () => {
  it("names Apparule in its one heading and the Play developer in its lead", () => {
    render(<ChildSafetyPage />);
    expect(
      screen.getByRole("heading", { level: 1, name: CHILD_SAFETY_PAGE.title }),
    ).toBeInTheDocument();
    const text = document.body.textContent ?? "";
    expect(text).toContain("Apparule");
    expect(text).toContain(`published on Google Play by ${PLAY_DEVELOPER}`);
    expect(text).toContain("Cuesoft Inc.");
  });

  it("states the standards against child sexual abuse and exploitation (CSAE)", () => {
    render(<ChildSafetyPage />);
    const text = document.body.textContent ?? "";
    expect(text).toContain("child sexual abuse and exploitation");
    expect(text).toContain("CSAE");
    expect(text).toContain("CSAM");
    expect(text).toContain("zero tolerance");
  });

  it("renders every section under its own heading and anchor", () => {
    const { container } = render(<ChildSafetyPage />);
    for (const [id, title] of SECTIONS) {
      const section = container.querySelector(`section#${id}`);
      expect(section, id).not.toBeNull();
      expect(
        within(section as HTMLElement).getByRole("heading", {
          level: 2,
          name: title,
        }),
      ).toBeInTheDocument();
    }
  });

  it("links every section from On This Page", () => {
    render(<ChildSafetyPage />);
    const contents = screen.getByRole("navigation", { name: "On This Page" });
    const hrefs = within(contents)
      .getAllByRole("link")
      .map((link) => link.getAttribute("href"));
    expect(hrefs).toEqual(SECTIONS.map(([id]) => `#${id}`));
  });

  it("names the child safety point of contact and links its address", () => {
    render(<ChildSafetyPage />);
    expect(
      screen.getByRole("heading", { name: "Child Safety Point of Contact" }),
    ).toBeInTheDocument();
    const links = screen.getAllByRole("link", { name: SUPPORT_EMAIL });
    expect(links.length).toBeGreaterThan(0);
    for (const link of links)
      expect(link).toHaveAttribute("href", `mailto:${SUPPORT_EMAIL}`);
  });

  it("gives the in-app report path", () => {
    render(<ChildSafetyPage />);
    const text = document.body.textContent ?? "";
    for (const label of ["Report Post", "Submit Report", "Report Group"])
      expect(text).toContain(label);
  });

  it("links the Terms and the privacy notice", () => {
    render(<ChildSafetyPage />);
    expect(
      screen.getByRole("link", { name: /Apparule terms/ }),
    ).toHaveAttribute("href", "https://terms.cuesoft.io/apparule/");
    expect(
      screen.getByRole("link", { name: /Privacy notice/ }),
    ).toHaveAttribute("href", "https://privacy.cuesoft.io/apparule/");
  });

  it("names the labels the app really shows", () => {
    const arb = read("mobile/flutter/lib/l10n/app_en.arb");
    for (const label of [
      '"ageSubtitle": "Apparule is for people 13 and over. Under 18s need a parent or guardian to agree."',
      '"ageAdult": "I am 18 or older"',
      '"ageTeen": "I am 13 to 17"',
      '"ageParentEmailLabel": "Parent or Guardian Email"',
      '"postOptionsReport": "Report Post"',
      '"reportSheetSubmit": "Submit Report"',
      '"reportSheetSentTitle": "Report sent"',
      '"reportSheetBlock": "Block {name}"',
      '"reportReasonNudity": "Nudity or sexual content"',
      '"chatActionReport": "Report"',
      '"chatReportAction": "Report"',
      '"chatBlockAction": "Block"',
      '"groupReport": "Report Group"',
      '"blockSheetBody": "They will not be able to message you, see your stories or find your profile. They will not be told that you blocked them."',
    ])
      expect(arb).toContain(label);
  });

  it("states the under 18 rules the API enforces", () => {
    const api = (file: string) => read(`api/common/internal/${file}`);
    expect(api("repository/accounts.go")).toContain(
      "func (p *Principal) Minor() bool { return p.AgeBand != AgeBand18Plus }",
    );
    expect(api("repository/messaging.go")).toContain(
      'func (p Peer) Minor() bool { return p.AgeBand != "18_plus" }',
    );
    const messaging = api("service/messaging.go");
    expect(messaging).toContain("if recipient.Minor() && !sender.Minor() {");
    expect(messaging).toContain("if member.Minor() {");
    expect(messaging).toContain('if q != "" && !me.Minor() && b.Minor() {');
    expect(messaging).toContain(
      "func related(followsSender, sharedOrder bool) bool { return followsSender || sharedOrder }",
    );
    expect(api("repository/stories.go")).toContain(
      "(s.audience = 'everyone' AND a.age_band = '18_plus')",
    );
    expect(api("repository/social.go")).toMatch(
      /func SuggestedDesigners[\s\S]*?a\.age_band = '18_plus'/,
    );
    expect(api("service/ads_slots.go")).toMatch(
      /if p\.Minor\(\) \{\s+return nil/,
    );
    expect(api("service/ads.go")).toContain(
      'if facts.AgeBand == nil || *facts.AgeBand != "18_plus" {',
    );
    expect(api("service/live.go")).toContain('case f.AgeBand != "18_plus":');
    expect(api("service/events.go")).toContain(
      "Events by accounts under 18 can't set a venue",
    );
    expect(api("service/glue_agebands.go")).toContain(
      "current == repository.AgeBand13to17 && in.Band == repository.AgeBand18Plus",
    );
  });

  it("states the upload check and the staff actions the code has", () => {
    const gate = read("api/uploads/src/moderation/gate-kind.ts");
    for (const route of [
      'post_media: "post"',
      'attachment: "attachment"',
      'story: "post"',
      'reel: "post"',
      'ad_creative: "post"',
      'event_cover: "post"',
      'live_cover: "post"',
    ])
      expect(gate).toContain(route);
    expect(read("api/uploads/src/moderation/moderation.client.ts")).toContain(
      "the gate fails closed, never open",
    );
    const moderation = read("api/common/internal/service/moderation.go");
    for (const action of [
      '"hide_post":',
      '"hide_story":',
      '"hide_event":',
      '"cut_live":',
      '"restrict_messaging":',
      '"suspend_account":',
    ])
      expect(moderation).toContain(action);
    expect(moderation).toContain("Messages: target.Messages");
  });

  it("names no country, nationality or currency", () => {
    render(<ChildSafetyPage />);
    const main = document.querySelector("main")?.textContent ?? "";
    expect(main.match(PLACE_OR_MONEY) ?? null).toBeNull();
    expect(main).not.toMatch(/[₦$£€]/);
  });
});
