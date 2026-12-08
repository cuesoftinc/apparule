// The child safety standards page: what Google Play's Child Safety Standards ask a published page to hold.
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import {
  PARENT_CONSENT_URL,
  PRIVACY_NOTICE_URL,
  SUPPORT_EMAIL,
  TERMS_URL,
} from "@/lib/support";
import { ChildSafetyPage } from "./ChildSafetyPage";
import { DeleteAccountPage } from "./DeleteAccountPage";
import { FOOTER } from "./landing-content";
import {
  CHILD_SAFETY_PAGE,
  DELETE_PAGE,
  SUPPORT_PAGE,
} from "./public-pages-content";
import { SupportPage } from "./SupportPage";

const REPO = resolve(__dirname, "../../../..");
const read = (path: string) => readFileSync(join(REPO, path), "utf8");
const API = (file: string) => read(`api/common/internal/${file}`);
const APP = (file: string) => read(`mobile/flutter/lib/${file}`);
const ARB = () => APP("l10n/app_en.arb");

// Every word of the page's copy, data first so a test reads what renders.
const PAGE_TEXT = JSON.stringify(CHILD_SAFETY_PAGE);
const fact = (title: string) =>
  [
    ...CHILD_SAFETY_PAGE.who.ages.facts,
    ...CHILD_SAFETY_PAGE.who.protections.facts,
    ...CHILD_SAFETY_PAGE.reports.facts,
  ].find((f) => f.title === title)?.body ?? "";
const way = (title: string) =>
  CHILD_SAFETY_PAGE.report.ways.find((w) => w.title === title);
const options = (title: string): readonly string[] => way(title)?.options ?? [];
const then = (title: string): string => way(title)?.then ?? "";

// Every sentence of the page's copy, one string each.
function sentences(value: unknown): string[] {
  if (typeof value === "string")
    return value.split(/(?<=[.!?:])\s+/).filter(Boolean);
  if (Array.isArray(value)) return value.flatMap(sentences);
  if (value && typeof value === "object")
    return Object.values(value).flatMap(sentences);
  return [];
}
const PAGE_SENTENCES = sentences(CHILD_SAFETY_PAGE);

// Interface chrome is Title Case: articles, coordinating conjunctions and every
// preposition stay lowercase unless first or last.
const LOWER = new Set(
  "a an the and but or nor for so yet as at by in of off on onto out over per to up via with from into under upon about after before below above near past than till until".split(
    " ",
  ),
);
function titleCaseFaults(title: string): string[] {
  const words = title.split(/\s+/);
  return words.flatMap((word, i) => {
    const bare = word.replace(/^[^A-Za-z0-9]+|[^A-Za-z0-9]+$/g, "");
    if (!/^[A-Za-z]/.test(bare)) return [];
    const edge = i === 0 || i === words.length - 1;
    if (!edge && LOWER.has(bare.toLowerCase()))
      return bare === bare.toLowerCase() ? [] : [`${title}: ${bare}`];
    return /^[A-Z]/.test(bare) ? [] : [`${title}: ${bare}`];
  });
}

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
    for (const label of [
      "Report Post",
      "Submit Report",
      "Press and hold the comment",
      "Group Info",
    ])
      expect(text).toContain(label);
    expect(text).not.toContain("Report Group");
    expect(text).not.toContain("anything you can see");
    expect(text).not.toContain("Everyone answers");
  });

  it("names only report ways staff can act on beyond dismissing", () => {
    const moderation = read("api/common/internal/service/moderation.go");
    const block = moderation.match(
      /var staffActions = map\[string\]\[\]string\{([\s\S]*?)\n\}/,
    )?.[1];
    expect(block).toBeDefined();
    const actions = new Map<string, string[]>();
    for (const [, action, kinds] of (block ?? "").matchAll(
      /"(\w+)":\s*\{([^}]*)\}/g,
    ))
      actions.set(
        action,
        [...kinds.matchAll(/"(\w+)"/g)].map((k) => k[1]),
      );
    expect(actions.size).toBeGreaterThan(1);
    const kinds = CHILD_SAFETY_PAGE.report.ways.flatMap((way) => way.kinds);
    expect(kinds.length).toBeGreaterThan(0);
    for (const kind of kinds) {
      const acting = [...actions].filter(
        ([action, list]) => action !== "dismiss" && list.includes(kind),
      );
      expect(acting.length, kind).toBeGreaterThan(0);
      expect(actions.get("suspend_account"), kind).toContain(kind);
    }
  });

  it("sends the subject kinds each report way names", () => {
    const lib = "mobile/flutter/lib/src/features";
    expect(read(`${lib}/safety/presentation/safety_sheets.dart`)).toMatch(
      /ReportSubject\(\s*(live \? ReportSubjectKind\.liveComment : )?ReportSubjectKind\.comment,\s+id,?\s*\)/,
    );
    for (const file of [
      "feed/presentation/comments_screen.dart",
      "feed/presentation/comments_sheet.dart",
      "reels/presentation/reel_comments_sheet.dart",
    ])
      expect(read(`${lib}/${file}`), file).toMatch(
        // A line the person just sent (content safety branch) has no Report.
        /onLongPress: (_mine\.contains\(row\)\s+\? null\s+: )?\(\) => unawaited\(\s+reportComment\(/,
      );
    expect(
      read(`${lib}/messaging/presentation/group_info_screen.dart`),
    ).toContain("ReportSubject(ReportSubjectKind.account, member.username)");
    expect(read(`${lib}/messaging/presentation/chat_screen.dart`)).toContain(
      "ReportSubject(ReportSubjectKind.message, message.id)",
    );
  });

  it("links the Terms and the privacy notice", () => {
    render(<ChildSafetyPage />);
    expect(
      within(screen.getByRole("main")).getByRole("link", {
        name: /Terms of Use/,
      }),
    ).toHaveAttribute("href", "https://terms.cuesoft.io/apparule/");
    expect(
      within(screen.getByRole("main")).getByRole("link", {
        name: /Privacy Notice/,
      }),
    ).toHaveAttribute("href", "https://privacy.cuesoft.io/apparule/");
  });

  it("calls the privacy notice by one name and links Apparule's own legal pages", () => {
    // The document is the Apparule Privacy Notice (privacy.cuesoft.io/apparule/,
    // ruling C102); its section on under 18s is the anchor below.
    const legal =
      FOOTER.columns.find((column) => column.heading === "Legal")?.links ?? [];
    expect(legal.length).toBe(3);
    const rows = [
      ...CHILD_SAFETY_PAGE.contact.links,
      ...SUPPORT_PAGE.more.links,
    ];
    const names = [
      ...legal
        .filter((link) => link.href === PRIVACY_NOTICE_URL)
        .map((link) => link.label),
      ...rows
        .filter((link) => "href" in link && link.href === PRIVACY_NOTICE_URL)
        .map((link) => link.title),
      DELETE_PAGE.privacy.label,
      DELETE_PAGE.privacy.lead,
    ];
    expect(names.length).toBe(5);
    for (const name of names)
      expect(name.toLowerCase()).toContain("privacy notice");
    expect(
      JSON.stringify([FOOTER, CHILD_SAFETY_PAGE, SUPPORT_PAGE, DELETE_PAGE]),
    ).not.toMatch(/privacy policy/i);
    for (const link of legal)
      expect(link.href, link.label).toMatch(
        /^https:\/\/(privacy|terms)\.cuesoft\.io\/apparule\//,
      );
    const href = (label: string) => legal.find((l) => l.label === label)?.href;
    expect(href("Terms of use")).toBe(TERMS_URL);
    expect(href("Age and parent consent")).toBe(PARENT_CONSENT_URL);
    expect(PARENT_CONSENT_URL).toBe(
      "https://privacy.cuesoft.io/apparule/#under-18s-and-parents-or-guardians",
    );
  });

  it("numbers only steps taken in order, never other ways to start", () => {
    const ways = CHILD_SAFETY_PAGE.report.ways;
    for (const w of ways) {
      // An alternative reads "Or ...", a separate task "To ...", and each
      // sequence starts a report or a block once.
      for (const step of w.steps)
        expect(step, w.title).not.toMatch(/^(Or|To)\b/);
      const starts = w.steps.filter((step) =>
        /\b(choose|tap) (Report|Block)\b/.test(step),
      );
      expect(starts.length, w.title).toBeLessThanOrEqual(1);
    }
    expect(options("A Message or Person").length).toBe(3);
    expect(options("Block Someone").length).toBe(3);
    const { container } = render(<ChildSafetyPage />);
    const lists = [...container.querySelectorAll("ul[data-options]")];
    expect(lists.length).toBe(2);
    for (const list of lists) {
      expect(
        list.closest("ol"),
        "options sit outside the numbered steps",
      ).toBeNull();
      for (const item of list.querySelectorAll("li"))
        expect(item.textContent ?? "").not.toMatch(/^\d/);
    }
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
      '"chatBlockAction": "Block"',
      '"chatMoreLabel": "More options"',
      '"groupInfoTitle": "Group Info"',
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
    // The chat and search rules spare only a sender or searcher whose band is
    // 18_plus, so the page names that answer and never "adults" (an adult who
    // gave no answer is not held to them).
    const protections = CHILD_SAFETY_PAGE.who.protections.facts;
    expect(protections.length).toBe(5);
    for (const f of protections)
      expect(`${f.title} ${f.body}`, f.title).not.toMatch(/\badults?\b/i);
    expect(protections[0].body).toBe(
      "An account that answered 18 or older can’t start a chat with them unless they follow that account or share an order with them.",
    );
    expect(protections[2].body).toMatch(
      /^An account that answered 18 or older can’t find them by name when starting a message,/,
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

  it("keeps only what report_subjects.go keeps and says so", () => {
    const subjects = read("api/common/internal/repository/report_subjects.go");
    const post = subjects.match(/func postTarget[\s\S]*?\n\}/)?.[0] ?? "";
    expect(post).toContain("ORDER BY position LIMIT 1");
    expect(post).toContain("t.MediaKeys = []string{*t.Preview.ThumbKey}");
    const story = subjects.match(/func storyTarget[\s\S]*?\n\}/)?.[0] ?? "";
    expect(story).toContain("t.MediaKeys = append(t.MediaKeys, *key)");
    expect(subjects).toContain("t.MediaKeys = []string{*recording}");
    expect(subjects).toContain("const EvidenceHoldDays = 30");
    const kept = CHILD_SAFETY_PAGE.reports.facts.find(
      (fact) => fact.title === "What you report is kept",
    )?.body;
    expect(kept).toContain("the first picture of a post or Reel");
    expect(kept).toContain("a story’s photo or video");
    expect(kept).not.toMatch(/reported photo or video/);
  });

  it("claims no search protection the designer and Explore search lack", () => {
    const social = read("api/common/internal/repository/social.go");
    const search = social.match(/func SearchDesigners[\s\S]*?\n\}/)?.[0] ?? "";
    const explore = social.match(/func ExploreIDs[\s\S]*?\n\}/)?.[0] ?? "";
    expect(search).not.toBe("");
    expect(explore).toContain("a.username ILIKE ?");
    if (!search.includes("age_band") || !explore.includes("age_band")) {
      for (const fact of CHILD_SAFETY_PAGE.who.protections.facts) {
        const text = `${fact.title} ${fact.body}`;
        expect(text).not.toMatch(/hard (for adults )?to find|can’t be found/i);
        if (/\bfind\b/.test(text)) expect(text).toContain("starting a message");
      }
    }
  });

  it("stays silent on the age question's once-per-device ask and unanswered accounts", () => {
    // The app asks the age once, on a device's first sign-in, and the API
    // holds an unanswered account to the 13 to 17 rules: a later lane fixes
    // both, so the page names neither.
    expect(APP("src/routing/router.dart")).toContain(
      "if (firstActionSeen) return homeLocation;",
    );
    expect(API("repository/accounts.go")).toContain(
      "func (p *Principal) Minor() bool { return p.AgeBand != AgeBand18Plus }",
    );
    expect(PAGE_TEXT).not.toMatch(
      /(never|not|n[’']t|without|no|until|before)\s+(\w+\s+){0,2}answer|unanswered|skip\w* the age|(treated|held|counted) (as|to)( if)?( the)? (under 18|13 to 17)|second account|first sign-in|once per device|this device|every protection for under 18s/i,
    );
    // Only these sentences speak of the age question or an answer to it, and
    // nothing says whom the protections apply to beyond their title.
    const asked = PAGE_SENTENCES.filter((line) =>
      /answer(?!s questions)|age question|\bappl(y|ies) to\b/i.test(line),
    );
    expect(asked).toEqual([
      "The age question has no choice below 13.",
      "An account that answered 13 to 17 can’t change itself to 18 or older.",
      "An account that answered 18 or older can’t start a chat with them unless they follow that account or share an order with them.",
      "An account that answered 18 or older can’t find them by name when starting a message, and they never appear in suggested designers.",
    ]);
    expect(Object.keys(CHILD_SAFETY_PAGE.who.protections).sort()).toEqual([
      "facts",
      "title",
    ]);
    expect(CHILD_SAFETY_PAGE.who.protections.title).toBe(
      "Protections for Ages 13 to 17",
    );
  });

  it("states the parent or guardian approval and its hold as the code holds it", () => {
    // The owner's copy, and the age step that sends the parent's address.
    const arb = ARB();
    expect(arb).toContain(
      '"ageTeenDetail": "A parent or guardian must agree before you can use Apparule."',
    );
    expect(arb).toContain(
      '"ageParentEmailHelper": "We will email them a link to approve you."',
    );
    expect(arb).toContain('"parentConsentRow": "Parent Approval"');
    expect(arb).toContain('"parentConsentResend": "Send New Link"');
    expect(arb).toContain(
      '"parentConsentDeclinedOnly": "Only the parent or guardian who declined can be asked again. To ask someone else, contact support."',
    );
    const ages = API("service/glue_agebands.go");
    expect(ages).toContain('ParentEmail   string `json:"parent_email"`');
    expect(ages).toContain(
      "if err := s.sendParentConsent(ctx, send); err != nil {",
    );
    expect(ages).toContain('if declinedBy != "" && declinedBy != parent {');
    expect(
      APP("src/features/auth/data/age_consent_repository_api.dart"),
    ).toContain("parent_email");
    // Waiting, declined and expired are all held: the API refuses every route
    // but the Parent Approval ones, the app routes only to the hold, and
    // nothing of a held account is shown to anyone.
    expect(API("repository/accounts.go")).toContain(
      "return p.AgeBand == AgeBand13to17 && p.ParentConsent != ParentConsentApproved",
    );
    expect(API("router/router.go")).toMatch(
      /if !parentOpen\[pattern\] \{\s+fn = h\.AwaitingParent\(fn\)/,
    );
    expect(APP("src/features/auth/domain/parent_consent.dart")).toContain(
      "bool get waiting => state != ParentConsentState.approved;",
    );
    expect(APP("src/routing/router.dart")).toContain(
      "return state.matchedLocation == holdLocation ? null : holdLocation;",
    );
    const hidden = /NOT a\.parent_held|a\.parent_held IS NOT TRUE/;
    const social = API("repository/social.go");
    for (const rule of ["postReadable", "commentVisible", "notBlocked"])
      expect(
        social.match(new RegExp(`const ${rule} = [^\\n]*`))?.[0],
        rule,
      ).toMatch(hidden);
    expect(
      API("repository/public.go").match(/const publicAuthor = [^\n]*/)?.[0],
    ).toMatch(hidden);
    expect(API("repository/messaging.go")).toMatch(
      /OR a\.parent_held( IS TRUE)? OR/,
    );

    expect(CHILD_SAFETY_PAGE.who.subtitle).toContain(
      "a parent or guardian must agree before you can use Apparule.",
    );
    const approves = fact("A parent or guardian approves 13 to 17");
    expect(approves).toContain("we email them a link to approve the account");
    expect(approves).toContain(
      "can’t use Apparule: it opens only on its Parent Approval screen, and no one else can see it",
    );
    expect(fact("If they decline or the link runs out")).toContain(
      "it can go only to the parent or guardian who declined",
    );
    // The approving link can withdraw the approval at any time: the account is
    // held again as declined, and only that parent can be asked again.
    expect(ages).toContain(
      "If you approve, you can withdraw your approval at any time from the same link.",
    );
    expect(ages).toMatch(
      /func \(s \*Services\) withdrawParentConsent[\s\S]*?SetParentConsentState\(ctx, tx, req\.AccountID, repository\.ParentConsentDeclined\)/,
    );
    expect(fact("They can withdraw their approval")).toBe(
      "A parent or guardian who approved can withdraw it at any time from the same link. The account goes back to its Parent Approval screen, and a new link can go only to them.",
    );
    expect(PAGE_TEXT).not.toMatch(/look around|browse|can’t post, comment/i);
  });

  it("names the profile, live chat and Blocked Accounts paths the app has", () => {
    const arb = ARB();
    for (const label of [
      '"reportSheetTitleProfile": "Report Profile"',
      '"blockSheetAction": "Block {name}"',
      '"blockedAccountsTitle": "Blocked Accounts"',
      '"unblockAction": "Unblock"',
      '"settingsAccountDataRow": "Account and Data"',
      '"settingsPrivacyRow": "Privacy and Consent"',
      '"reportMoreLabel": "More"',
    ])
      expect(arb).toContain(label);
    const lib = "src/features";
    const profile = APP(
      `${lib}/profile/presentation/public_profile_screen.dart`,
    );
    expect(profile).toContain(
      "ReportSubject(ReportSubjectKind.account, profile.username)",
    );
    expect(profile).toContain("l10n.reportSheetTitleProfile,");
    expect(profile).toContain("l10n.blockSheetAction('@${profile.username}'),");
    expect(
      APP(`${lib}/live_events/presentation/live_viewer_screen.dart`),
    ).toMatch(
      /onLongPress: _reportable\(c\)\s+\? \(\) => unawaited\(_reportLine\(c\)\)/,
    );
    expect(APP(`${lib}/safety/presentation/safety_sheets.dart`)).toContain(
      "live ? ReportSubjectKind.liveComment : ReportSubjectKind.comment",
    );
    expect(APP(`${lib}/profile/presentation/settings_screen.dart`)).toContain(
      "open(SettingsPage.accountData, const AccountDataRoute())",
    );
    expect(
      APP(`${lib}/profile/presentation/account_data_screen.dart`),
    ).toContain(
      "onPressed: () => const PrivacySettingsRoute().push<void>(context)",
    );
    expect(
      APP(`${lib}/profile/presentation/privacy_settings_screen.dart`),
    ).toContain(
      "onPressed: () => const BlockedAccountsRoute().push<void>(context)",
    );
    // A block takes the blocked person's content off every screen at once.
    expect(APP(`${lib}/safety/presentation/block_actions.dart`)).toMatch(
      /leave the\s+(\/\/\/\s+)?screen at once \(the server drops them\)/,
    );
    expect(API("repository/social.go")).toContain("NOT app_blocked($1, a.id)");

    expect(options("A Message or Person")).toContain(
      "On their profile, tap More (⋯) and choose Report Profile.",
    );
    expect(way("A Comment")?.body).toContain("in a live stream’s chat");
    const block = way("Block Someone");
    expect(block?.body).toContain(
      "What they posted leaves your screens at once.",
    );
    expect(then("Block Someone")).toContain(
      "open Settings, then Account and Data, Privacy and Consent and Blocked Accounts",
    );
  });

  it("rests the age choices, the report's privacy and the block entry points on the code", () => {
    // The age step offers 18 or older and 13 to 17 only; the API takes no other band.
    const bands = APP("src/features/auth/domain/age_band.dart");
    expect([...bands.matchAll(/^\s{2}(\w+),$/gm)].map((m) => m[1])).toEqual([
      "adult",
      "teen",
    ]);
    expect(API("service/glue_agebands.go")).toContain(
      "if in.Band != repository.AgeBand13to17 && in.Band != repository.AgeBand18Plus {",
    );
    expect(fact("Not for anyone under 13")).toContain(
      "The age question has no choice below 13.",
    );
    // Only staff read the report queue or act on a report.
    const moderation = API("service/moderation.go");
    for (const fn of ["ModerationQueueOf", "ActOnReportDays"])
      expect(moderation, fn).toMatch(
        new RegExp(
          `func \\(s \\*Services\\) ${fn}\\([^)]*\\)[^{]*\\{\\s+if err := requireStaff\\(p\\); err != nil \\{`,
        ),
      );
    expect(CHILD_SAFETY_PAGE.report.subtitle).toContain(
      "Your report is private, and only our moderation staff see it.",
    );
    // Block on the Report sent sheet only when it names someone, and in a
    // chat's More options only in a one-to-one chat.
    expect(APP("src/features/safety/presentation/safety_sheets.dart")).toMatch(
      /if \(blockName != null\)\s+Button\(\s+label: l10n\.reportSheetBlock\(blockName!\)/,
    );
    expect(APP("src/features/messaging/presentation/chat_screen.dart")).toMatch(
      /if \(direct\)\s+MessageActionItem<_ChatMore>\(\s+icon: AppIcons\.block,\s+label: l10n\.chatBlockAction,/,
    );
    expect(options("Block Someone")).toEqual([
      "On their profile, tap More (⋯) and choose Block.",
      "After a report, tap Block when the Report sent sheet offers it.",
      "In a one-to-one chat, open More options (⋯) and choose Block.",
    ]);
  });

  it("promises no report path that staff can only dismiss", () => {
    const moderation = API("service/moderation.go");
    const block =
      moderation.match(
        /var staffActions = map\[string\]\[\]string\{([\s\S]*?)\n\}/,
      )?.[1] ?? "";
    const onlyDismissed = ["conversation"].filter((kind) =>
      [...block.matchAll(/"(\w+)":\s*\{([^}]*)\}/g)].every(
        ([, action, kinds]) =>
          action === "dismiss" || !kinds.includes(`"${kind}"`),
      ),
    );
    expect(onlyDismissed).toEqual(["conversation"]);
    // Chat More options and Group Info both offer Report of the whole chat.
    expect(
      APP("src/features/messaging/presentation/chat_screen.dart"),
    ).toContain("ReportSubjectKind.conversation");
    expect(PAGE_TEXT).not.toMatch(/Report Group/i);
    // A report whose object is a chat, conversation or group, or a Report
    // chosen from a chat's or a group's own menu rather than on a message or
    // a person.
    expect(PAGE_SENTENCES.length).toBeGreaterThan(60);
    const whole = PAGE_SENTENCES.filter(
      (line) =>
        /\breport\w*(\s+\S+){0,3}?\s+(chats?|conversations?|groups?)\b/i.test(
          line,
        ) ||
        (/\b(More options|Group Info|chat|group)\b/i.test(line) &&
          /\bchoose Report\b(?! Post| Profile)/.test(line) &&
          !/press and hold a message|next to the person/.test(line)),
    );
    expect(whole).toEqual([]);
    // Only these sentences speak of a chat, a group or a conversation, so no
    // line can offer a report or a flag of the whole chat or group.
    const chats = PAGE_SENTENCES.filter((line) =>
      /\b(chats?|groups?|conversations?|threads?)\b/i.test(line),
    );
    expect(chats).toEqual([
      "No chats from 18 or older accounts they don’t follow",
      "An account that answered 18 or older can’t start a chat with them unless they follow that account or share an order with them.",
      "No group chats from strangers",
      "No one they don’t follow or share an order with can add them to a group chat.",
      "Under a post or a Reel, or in a live stream’s chat:",
      "In a chat, press and hold a message and choose Report.",
      "In a group you don’t own, open Group Info, tap More (⋯) next to the person and choose Report.",
      "In a one-to-one chat, open More options (⋯) and choose Block.",
    ]);
    expect(PAGE_TEXT).not.toMatch(
      /\b(flag|report|send|escalate|raise)\w*\s+(\S+\s+){0,3}(whole|entire|the) (chat|group|conversation)/i,
    );
  });

  it("gives the report's evidence copy no time the hold can't keep", () => {
    // A dismissal drops the hold, a later report on the same subject joins the
    // hold already running, and the sweep deletes every hold at its end with
    // no way to keep one longer: the page promises at most the hold's days.
    expect(API("service/moderation.go")).toContain(
      "a dismissal also drops the evidence hold",
    );
    const subjects = API("repository/report_subjects.go");
    expect(subjects).toContain("AND held_until > now())");
    expect(subjects).toContain(
      "DELETE FROM evidence_hold WHERE held_until < now() RETURNING object_keys",
    );
    expect(API("sweep/social_retention.go")).toContain(
      "repository.ExpireEvidence(ctx, tx)",
    );
    const days = subjects.match(/const EvidenceHoldDays = (\d+)/)?.[1];
    expect(days).toBe("30");
    const kept = fact("What you report is kept");
    expect(kept).toContain(
      `a copy of what staff need to review it is kept for up to ${days} days,`,
    );
    expect(kept.match(/\b\d+\s*days?\b|month|week|year/gi)).toEqual([
      `${days} days`,
    ]);
    if (!/legal_hold|held_until = .*greatest|extend/i.test(subjects))
      expect(PAGE_TEXT).not.toMatch(
        /\bkeep(s|ing)? (what|whatever|everything|it|them|records?|evidence)\b|preserv|retain|as long as (the )?law|the law (asks|requires) us to keep/i,
      );
  });

  it("titles every On This Page row as the section heading it opens", () => {
    const { container } = render(<ChildSafetyPage />);
    const contents = screen.getByRole("navigation", { name: "On This Page" });
    const rows = within(contents).getAllByRole("link");
    expect(rows.length).toBe(SECTIONS.length);
    for (const row of rows) {
      const id = row.getAttribute("href")?.slice(1) ?? "";
      const heading = container.querySelector(`section#${id} h2`)?.textContent;
      expect(row.querySelector("span > span")?.textContent, id).toBe(heading);
    }
  });

  it("writes the chrome of all three public pages in Title Case", () => {
    const c = CHILD_SAFETY_PAGE;
    const chrome = [
      c.header.eyebrow,
      c.header.title,
      c.contents.title,
      ...c.contents.links.map((link) => link.title),
      c.standards.eyebrow,
      c.standards.title,
      c.who.eyebrow,
      c.who.title,
      c.who.ages.title,
      c.who.protections.title,
      c.report.eyebrow,
      c.report.title,
      ...c.report.ways.map((w) => w.title),
      c.report.reason.title,
      c.reports.eyebrow,
      c.reports.title,
      c.contact.eyebrow,
      c.contact.title,
      c.contact.card.title,
      c.contact.emergency.title,
      c.contact.related,
      // Rows that open a page are chrome, as the On This Page rows are.
      ...c.contact.links.map((link) => link.title),
      ...SUPPORT_PAGE.more.links.map((link) => link.title),
      DELETE_PAGE.header.eyebrow,
      DELETE_PAGE.header.title,
      ...DELETE_PAGE.ways.map((w) => w.title),
      DELETE_PAGE.next.eyebrow,
      DELETE_PAGE.next.title,
      DELETE_PAGE.deleted.title,
      DELETE_PAGE.kept.title,
      DELETE_PAGE.privacy.label,
      SUPPORT_PAGE.header.eyebrow,
      SUPPORT_PAGE.header.title,
      SUPPORT_PAGE.email.title,
      SUPPORT_PAGE.phone.title,
      SUPPORT_PAGE.more.eyebrow,
      SUPPORT_PAGE.more.title,
    ];
    expect(chrome.length).toBeGreaterThan(48);
    expect(chrome.flatMap(titleCaseFaults)).toEqual([]);
  });

  it.each([
    ["child safety", ChildSafetyPage],
    ["support", SupportPage],
    ["delete account", DeleteAccountPage],
  ])("gives each card on the %s page its own icon", (_name, Page) => {
    const { container } = render(<Page />);
    const icons = [...container.querySelectorAll("article")].map((card) =>
      card.querySelector("svg[data-glyph]")?.getAttribute("data-glyph"),
    );
    expect(icons.length).toBeGreaterThan(1);
    expect(new Set(icons).size).toBe(icons.length);
  });

  it("gives each icon one meaning across the three public pages", () => {
    const meaning = new Map<string, Set<string>>();
    for (const Page of [ChildSafetyPage, SupportPage, DeleteAccountPage]) {
      const { container, unmount } = render(<Page />);
      for (const card of container.querySelectorAll("article")) {
        const glyph =
          card.querySelector("svg[data-glyph]")?.getAttribute("data-glyph") ??
          "";
        const title = card.querySelector("h2, h3")?.textContent ?? "";
        meaning.set(glyph, (meaning.get(glyph) ?? new Set()).add(title));
      }
      unmount();
    }
    expect(meaning.size).toBeGreaterThan(8);
    // Mail is the one shared glyph: every card that is an email address.
    for (const [glyph, titles] of meaning)
      if (glyph !== "mail") expect([...titles], glyph).toHaveLength(1);
    expect(meaning.get("user")).toEqual(new Set(["Call Us"]));
    expect(meaning.get("settings")).toEqual(new Set(["In the App"]));
  });

  it("shows email cards with the mail icon on every public page", () => {
    for (const Page of [ChildSafetyPage, SupportPage, DeleteAccountPage]) {
      const { container, unmount } = render(<Page />);
      const email = [...container.querySelectorAll("article")].filter((card) =>
        /\b(Email Us|By Email|Point of Contact)\b/.test(
          card.querySelector("h2, h3")?.textContent ?? "",
        ),
      );
      expect(email.length).toBe(1);
      expect(
        email[0].querySelector("svg[data-glyph]")?.getAttribute("data-glyph"),
      ).toBe("mail");
      unmount();
    }
  });

  it("wraps every step, fact and link line so no word sits alone", () => {
    const { container } = render(<ChildSafetyPage />);
    const lines = [
      ...container.querySelectorAll("ol li > span:last-child"),
      ...container.querySelectorAll("ul[data-options] li > span:last-child"),
      ...container.querySelectorAll("ul li span.flex-col > span"),
      ...container.querySelectorAll("article > p"),
      ...container.querySelectorAll("[data-words] + p"),
    ];
    expect(lines.length).toBeGreaterThan(35);
    for (const line of lines)
      expect(line.className, line.textContent ?? "").toContain("text-pretty");
    const titles = [...container.querySelectorAll("[data-words]")];
    expect(titles.length).toBe(6);
    for (const title of titles)
      expect(title.className, title.textContent ?? "").toContain(
        "text-balance",
      );
  });

  it("starts the Ages and Protections lists on one shared row", () => {
    const { container } = render(<ChildSafetyPage />);
    const grid = container.querySelector('[data-grid="who-lists"]');
    expect(grid?.className).toContain("min-[744px]:grid-cols-2");
    const columns = [...(grid?.children ?? [])];
    expect(columns.length).toBe(2);
    for (const column of columns) {
      // A title and its list only: a lead line in one column alone would push
      // its list below the other's.
      expect(
        [...column.children].map((child) => child.tagName),
        column.textContent ?? "",
      ).toEqual(["H3", "UL"]);
      expect(column.className).toContain("grid-rows-subgrid");
      expect(column.className).toContain("row-span-2");
    }
  });

  it("puts the green check on no fact row of the three public pages", () => {
    // Fact rows hold prohibitions, deleted data and kept records: the neutral
    // mark, never the check that means granted or done.
    let rows = 0;
    for (const Page of [ChildSafetyPage, SupportPage, DeleteAccountPage]) {
      const { container, unmount } = render(<Page />);
      expect(
        container.querySelectorAll(
          'svg[data-glyph="check-14"], .bg-ln-fits-tint, .text-ln-fits',
        ).length,
      ).toBe(0);
      for (const item of container.querySelectorAll(
        'ul[data-list="facts"] > li',
      )) {
        rows += 1;
        expect(
          item.querySelector(':scope > [data-mark="dot"]'),
          item.textContent ?? "",
        ).not.toBeNull();
      }
      unmount();
    }
    expect(rows).toBeGreaterThan(20);
  });

  it("names no country, nationality or currency", () => {
    render(<ChildSafetyPage />);
    const main = document.querySelector("main")?.textContent ?? "";
    expect(main.match(PLACE_OR_MONEY) ?? null).toBeNull();
    expect(main).not.toMatch(/[₦$£€]/);
  });
});
