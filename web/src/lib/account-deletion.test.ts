// What deletion removes and keeps: every line is held to the sweep code that
// makes it true, and the app's Delete Account screen says the same words.
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, expect, it } from "vitest";
import {
  CAPTURE_PHOTOS_NOTE,
  DELETED,
  DELETION_GRACE_DAYS,
  KEPT,
  KEPT_ANCHOR,
  KEPT_NOTE,
  WITHDRAW_NOTE,
} from "./account-deletion";
import { APP_DELETE_ACCOUNT_URL, DELETE_ACCOUNT_PATH } from "./support";

const REPO = resolve(__dirname, "../../..");
const read = (path: string) => readFileSync(join(REPO, path), "utf8");
const PURGE = "api/common/internal/sweep/account_purge.go";
const DELETION_TESTS =
  "api/common/internal/service/account_deletion_integration_test.go";
const PRIVACY_TESTS =
  "api/common/internal/service/deletion_privacy_integration_test.go";

// Each fact, then code that must hold for it to be true.
const EVIDENCE: Record<string, [string, RegExp][]> = {
  profile: [
    [PURGE, /"display_name":\s+`'Deleted user'`/],
    [PURGE, /"username":\s+`'deleted_' \|\|/],
    [PURGE, /"avatar_url":\s+`NULL`/],
    [PURGE, /"profile_location":\s+`NULL`/],
    [PURGE, /"bio":\s+`''`/],
    [PURGE, /"bank_name":\s+`NULL`/],
    [PURGE, /"account_name":\s+`NULL`/],
    [PURGE, /"apple_sub":\s+`NULL`/],
    [PURGE, /"google_sub":\s+`'deleted:' \|\| a\.id`/],
  ],
  photos: [
    [
      PURGE,
      /\{"workspaces", `DELETE FROM workspace WHERE id IN \(` \+ soleWorkspaces/,
    ],
    [
      "api/common/internal/sweep/sweep.go",
      /keys = append\(keys, purged\.\.\.\)/,
    ],
    [PURGE, /"snapshot":\s+`'\{"measurements": \[\]\}'`/],
    [
      PURGE,
      /UPDATE request SET `\+setList\(AnonymousOrder\)\+` WHERE customer_account_id = \$1::uuid/,
    ],
    [PRIVACY_TESTS, /func TestADeletedCustomersOrderKeepsNothingThatNamesThem/],
  ],
  activity: [
    [PURGE, /case ref\.action == 'c':\s+sql = `DELETE FROM ` \+ table/],
    [
      PURGE,
      /UNION SELECT k FROM post_media m JOIN post p ON p\.id = m\.post_id, unnest\(ARRAY\[m\.object_key, m\.poster_object_key\]\) k/,
    ],
    [
      PURGE,
      /UNION SELECT k FROM story_item s, unnest\(ARRAY\[s\.object_key, s\.poster_object_key\]\) k WHERE s\.author_id = \$1::uuid/,
    ],
    [
      PURGE,
      /UNION SELECT l\.recording_object_key FROM live_stream l WHERE \(l\.host_id = \$2::uuid OR l\.organiser_id = \$1::uuid\)/,
    ],
    [DELETION_TESTS, /func TestDeletingADesignerErasesEveryFileTheyOwn/],
    [DELETION_TESTS, /func TestDeletingADesignerRemovesTheEventsTheyHost/],
    [
      PURGE,
      /\{"events", `DELETE FROM event x WHERE x\.created_by = \$1::uuid OR x\.host_id = \$2::uuid`/,
    ],
  ],
  messages: [
    [
      PURGE,
      /UPDATE message SET body = NULL, media_id = NULL, reaction = NULL, shared_ref = NULL, deleted_at = now\(\)\s+WHERE sender_id = \$1::uuid/,
    ],
    [
      "web/src/components/dashboard/messages/ChatBubble.tsx",
      /This message was deleted/,
    ],
  ],
  records: [
    [
      PURGE,
      /"request\.customer_account_id":\s+"the order, kept as a transaction record"/,
    ],
    [
      PURGE,
      /"payout\.designer_id":\s+"the payout, kept as a transaction record"/,
    ],
    [PURGE, /"ad_charge\.campaign_id":\s+"the charge/],
    [PURGE, /"ad_receipt\.campaign_id":\s+"the receipt/],
    [PURGE, /"ledger_entry\.campaign_id":\s+"the ledger line/],
    [
      PURGE,
      /"delivery":\s+`jsonb_build_object\('recipient_name', 'Deleted user', 'phone', '', 'line1', '', 'city', '', 'state', '', 'country', coalesce\(delivery->>'country', ''\)\)`/,
    ],
    [PURGE, /"notes":\s+`''`/],
    [PURGE, /"tracking":\s+`NULL`/],
    [PRIVACY_TESTS, /func TestADeletedCustomersOrderKeepsNothingThatNamesThem/],
    [PRIVACY_TESTS, /func TestADeletedDesignerLeavesTheCustomersOrderWhole/],
    // Payment records name no one: provider events keep the money fields only.
    [
      "api/common/internal/repository/money.go",
      /var ProviderEventFields = \[\]string\{"amount", "currency", "domain", "fees", "id", "provider_ref", "reference", "requested_amount", "status", "transfer_code"\}/,
    ],
    [
      "api/common/internal/sweep/sweep.go",
      /repository\.ScrubProviderEvents\(ctx, tx\)/,
    ],
    [PRIVACY_TESTS, /func TestAWebhookKeepsNothingThatNamesThePayer/],
    [PRIVACY_TESTS, /func TestRetentionScrubsThePayerFromStoredEvents/],
  ],
  anonymous: [
    [
      PURGE,
      /if !kept \{\s+if _, err := tx\.Exec\(ctx, `DELETE FROM account WHERE id = \$1::uuid`/,
    ],
    [PURGE, /DELETE FROM ad_creative WHERE campaign_id IN/],
    [
      PURGE,
      /var KeptAccountColumns = map\[string\]string\{\s+"id":\s+"[^"]+",\s+"created_at": "the date the account was made",\s+\}/,
    ],
    [DELETION_TESTS, /func TestEveryAccountColumnIsAnonymisedOrKept/],
  ],
  threads: [
    [
      "api/common/internal/sweep/sweep.go",
      /"threads":\s+func\(\) \(int64, error\) \{ return repository\.PruneThreads\(ctx, tx, 30\*24\*time\.Hour\)/,
    ],
    [
      PURGE,
      /"thread_message\.author_account_id": "the order's thread, pruned 30 days after the order closes"/,
    ],
  ],
  reports: [
    // A report never holds the purge back: it is marked, and keeps its preview and evidence for at most 30 days from the report.
    [
      PURGE,
      /\{"reports", `UPDATE report r SET subject_erased = true FROM account a WHERE a\.id = \$1::uuid AND ` \+ aboutAccount/,
    ],
    [
      "api/common/internal/repository/report_subjects.go",
      /UPDATE report r SET subject_preview = '\{"text": ""\}'\s+WHERE r\.subject_erased AND r\.subject_preview <> '\{"text": ""\}'::jsonb\s+AND \(r\.created_at <= now\(\) - make_interval\(days => \$1\)\s+OR r\.status <> 'open' AND NOT EXISTS [^`]*h\.held_until > now\(\)\)\)`, EvidenceHoldDays\)/,
    ],
    [
      "api/common/internal/sweep/social_retention.go",
      /repository\.ScrubErasedReports\(ctx, tx\)/,
    ],
    [
      DELETION_TESTS,
      /func TestAReportedAccountIsPurgedOnTimeAndItsReportsKeepWhatTheyNeed/,
    ],
    [
      DELETION_TESTS,
      /func TestAnOpenReportAboutAPurgedAccountIsBlankedAt30Days/,
    ],
    [
      DELETION_TESTS,
      /func TestAClosedReportAboutAPurgedAccountKeepsItsPreviewOnlyWhileHeldWithin30Days/,
    ],
    [
      "api/common/internal/repository/report_subjects.go",
      /const EvidenceHoldDays = 30/,
    ],
    [
      "api/common/internal/sweep/social_retention.go",
      /repository\.ExpireEvidence\(ctx, tx\)/,
    ],
    [
      DELETION_TESTS,
      /func TestDeletingARenamedAccountRemovesWhatNamesItsOldName/,
    ],
  ],
  // Outside this repository: cuesoft-iac stacks/Pulumi.cuesoft.yaml gives the
  // media bucket softDeleteDays: 7, and Cloud Logging's default bucket keeps 30 days.
  copies: [],
};

// The words each line must keep: the promise itself, as the evidence above backs it.
const WORDS: Record<string, string[]> = {
  profile: [
    "name, email, username, photo, bio and location",
    "bank details",
    "Google or Apple account",
  ],
  photos: [
    "Every capture’s photos, your measurements, including the copy on each order you placed, and your 3D body model",
  ],
  activity: [
    "Your looks and stories with their photos and videos",
    "live recordings",
    "comments, likes, saves, reposts, follows and blocks",
    "the events you hosted",
  ],
  messages: ["every message you sent are erased", "you leave every chat"],
  records: [
    "kept as transaction records for as long as tax and company law require",
    "sponsored posts",
    "the country they were sent to",
    "the recipient’s name, phone and address, your measurements, your notes and the tracking number are erased",
  ],
  anonymous: [
    "anonymous record named Deleted user, which keeps nothing about you but the date the account was made",
  ],
  threads: ["deleted 30 days after it closes"],
  reports: [
    "For its review, a report keeps your name, what it names and the copies it holds as evidence for no more than 30 days from the report",
    "stays without your name or what you posted",
  ],
  copies: ["no more than 30 days", "up to 7 more days"],
};

// The words each kept fact's short line, which both screens show, must keep.
const SHORT_WORDS: Record<string, string[]> = {
  records: [
    "Orders, payments, payouts and sponsored post charges",
    "for as long as the law requires",
    "without your address or measurements",
  ],
  anonymous: ["anonymous Deleted user"],
  threads: ["stay until 30 days after it closes"],
  reports: [
    "stay as safety records",
    "keeping your name, what they name and their evidence for no more than 30 days from the report",
  ],
  copies: ["up to 30 days", "up to 7 more days"],
};

const ARB_ROWS = {
  profile: "Profile",
  photos: "Photos",
  activity: "Activity",
  messages: "Messages",
} as const;

function arb(key: string): string | undefined {
  return read("mobile/flutter/lib/l10n/app_en.arb").match(
    new RegExp(`"${key}": "([^"]*)"`),
  )?.[1];
}

describe("what deletion removes and keeps", () => {
  it.each(Object.entries({ ...DELETED, ...KEPT }))(
    "%s is what the sweep does",
    (key, fact) => {
      expect(EVIDENCE[key], `evidence for ${key}`).toBeDefined();
      for (const [path, code] of EVIDENCE[key] ?? [])
        expect(read(path), `${key}: ${path}`).toMatch(code);
      for (const words of WORDS[key] ?? []) expect(fact.body).toContain(words);
      expect(WORDS[key]?.length, `words for ${key}`).toBeGreaterThan(0);
    },
  );

  it("lists every fact the evidence names", () => {
    expect(Object.keys(EVIDENCE).sort()).toEqual(
      Object.keys({ ...DELETED, ...KEPT }).sort(),
    );
  });

  it("gives the grace the API enforces", () => {
    expect(read("api/common/internal/service/signin.go")).toContain(
      `const DeletionGrace = ${DELETION_GRACE_DAYS} * 24 * time.Hour`,
    );
  });

  it("is what the app's Delete Account screen says", () => {
    const screen = read(
      "mobile/flutter/lib/src/features/profile/presentation/delete_account_screen.dart",
    );
    for (const [key, name] of Object.entries(ARB_ROWS)) {
      const fact = DELETED[key as keyof typeof DELETED];
      expect(arb(`deleteAccount${name}Title`), key).toBe(fact.title);
      expect(arb(`deleteAccount${name}Detail`), key).toBe(fact.short);
      expect(screen).toContain(`l10n.deleteAccount${name}Detail`);
    }
    expect(screen.match(/detail: l10n\.deleteAccount\w+Detail/g)).toHaveLength(
      Object.keys(DELETED).length,
    );
    expect(arb("deleteAccountRetentionNote")).toBe(KEPT_NOTE);
    expect(arb("deleteAccountSubtitle")).toContain(
      `deleted after ${DELETION_GRACE_DAYS} days`,
    );
  });

  it("keeps the address and measurements off the kept records", () => {
    expect(KEPT_NOTE).toContain("without your address or measurements");
  });

  it("gives every kept fact on both screens", () => {
    const keys = Object.keys(KEPT);
    expect(keys.length).toBeGreaterThan(0);
    for (const [key, fact] of Object.entries(KEPT)) {
      expect(fact.short.length, key).toBeGreaterThan(0);
      expect(KEPT_NOTE, key).toContain(fact.short);
      for (const words of SHORT_WORDS[key] ?? [])
        expect(fact.short).toContain(words);
      expect(
        SHORT_WORDS[key]?.length,
        `short words for ${key}`,
      ).toBeGreaterThan(0);
    }
    expect(Object.keys(SHORT_WORDS).sort()).toEqual([...keys].sort());
  });

  it("links the screens to the kept list of the public page", () => {
    expect(read("web/src/components/landing/DeleteAccountPage.tsx")).toMatch(
      /\{ id: KEPT_ANCHOR, mark: "neutral" as const, \.\.\.page\.kept \}/,
    );
    expect(KEPT_ANCHOR).toBe("kept-heading");
    const screen = read(
      "mobile/flutter/lib/src/features/profile/presentation/delete_account_screen.dart",
    );
    expect(screen).toContain("l10n.deleteAccountKeptLabel");
    expect(screen).toContain("l10n.deleteAccountRetentionNote");
    expect(screen).toContain("open(kDeleteAccountKeptUrl)");
    expect(APP_DELETE_ACCOUNT_URL).toBe("https://apparule.com/delete-account");
    expect(read("mobile/flutter/lib/src/core/support_link.dart")).toContain(
      `const String kDeleteAccountKeptUrl =\n    '$kPublicOrigin${DELETE_ACCOUNT_PATH}#${KEPT_ANCHOR}';`,
    );
    expect(arb("deleteAccountKeptLabel")).toBe("What Is Kept");
    expect(arb("deleteAccountKeptLink")).toBe("Read the Account Deletion Page");
  });
});

describe("what the vault and orders say about keeping measurements", () => {
  it("gives the capture photo retention the API enforces, as the app does", () => {
    expect(read("api/common/internal/service/vault.go")).toContain(
      "const CaptureRetention = 30 * 24 * time.Hour",
    );
    expect(CAPTURE_PHOTOS_NOTE).toContain("30 days after a session is saved");
    expect(arb("privacyRetentionBody")?.startsWith(CAPTURE_PHOTOS_NOTE)).toBe(
      true,
    );
    for (const pane of [
      "web/src/components/dashboard/vault/MeasurementsPanel.tsx",
      "web/src/components/dashboard/settings/PrivacyPane.tsx",
    ])
      expect(read(pane), pane).toContain("{CAPTURE_PHOTOS_NOTE}");
  });

  it("erases a withdrawn order's measurements when it says it does", () => {
    expect(WITHDRAW_NOTE).toContain("snapshot deleted after 30 days");
    expect(arb("withdrawSheetBody")).toBe(WITHDRAW_NOTE);
    expect(read("api/common/internal/sweep/sweep.go")).toMatch(
      /repository\.PruneWithdrawnSnapshots\(ctx, tx, 30\*24\*time\.Hour\)/,
    );
    expect(read("api/common/internal/repository/orders.go")).toMatch(
      /UPDATE request SET snapshot = jsonb_set\(snapshot, '\{measurements\}', '\[\]'\) - 'missing'\s+WHERE status IN \('cancelled', 'declined'\)/,
    );
    expect(read(PRIVACY_TESTS)).toContain(
      "func TestAWithdrawnOrdersMeasurementsGoAfterThirtyDays",
    );
    expect(
      read("web/src/components/dashboard/orders/OrderDetailPane.tsx"),
    ).toContain(": WITHDRAW_NOTE");
  });
});
