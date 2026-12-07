// What deletion removes and keeps: every line is held to the sweep code that
// makes it true, and the app's Delete Account screen says the same words.
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, expect, it } from "vitest";
import {
  DELETED,
  DELETION_GRACE_DAYS,
  KEPT,
  KEPT_NOTE,
} from "./account-deletion";

const REPO = resolve(__dirname, "../../..");
const read = (path: string) => readFileSync(join(REPO, path), "utf8");
const PURGE = "api/common/internal/sweep/account_purge.go";

// Each fact, then code that must hold for it to be true.
const EVIDENCE: Record<string, [string, RegExp][]> = {
  profile: [
    [
      PURGE,
      /display_name = 'Deleted user',\s+avatar_url = NULL, profile_location = NULL, bio = ''/,
    ],
    [
      PURGE,
      /UPDATE designer_profile SET display_name = 'Deleted user', bio = '', kyc_reason = NULL,\s+recipient_code = NULL, bank_code = NULL, bank_name = NULL, account_last4 = NULL, account_name = NULL/,
    ],
    [PURGE, /apple_sub = NULL, apple_refresh_ciphertext = NULL/],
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
  ],
  activity: [
    [PURGE, /case ref\.action == 'c':\s+sql = `DELETE FROM ` \+ table/],
    [
      PURGE,
      /\{"events", `DELETE FROM event WHERE created_by = \$1::uuid OR host_id = \$2::uuid`/,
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
  ],
  anonymous: [
    [
      PURGE,
      /if !kept \{\s+if _, err := tx\.Exec\(ctx, `DELETE FROM account WHERE id = \$1::uuid`/,
    ],
    [PURGE, /DELETE FROM ad_creative WHERE campaign_id IN/],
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
    [
      PURGE,
      /UPDATE report SET subject_preview = '\{"text": ""\}' WHERE subject_preview->>'author_username' = \$1/,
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
  photos: ["Every capture’s photos, your measurements and your 3D body model"],
  activity: [
    "stories, comments, likes, saves, reposts, follows and blocks",
    "the events you hosted",
  ],
  messages: ["every message you sent are erased", "you leave every chat"],
  records: [
    "kept as transaction records for as long as tax and company law require",
    "sponsored posts",
  ],
  anonymous: ["anonymous record named Deleted user, with nothing else on it"],
  threads: ["deleted 30 days after it closes"],
  reports: ["without your name or what you posted"],
  copies: ["no more than 30 days", "up to 7 more days"],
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
});
