import { N_ } from "@/i18n/marker";
// What deleting an Apparule account removes and keeps, as the retention sweep
// does it (api/common/internal/sweep/account_purge.go). The public deletion
// page, the web's Delete Account pane and the app's Delete Account screen
// (mobile app_en.arb) all say this; account-deletion.test.ts holds each line
// to the code that makes it true.

export interface DeletionFact {
  /** Row title, sentence case. */
  title: string;
  /** The short line of the Delete Account pane and the app screen. */
  short: string;
  /** The full line of the public deletion page. */
  body: string;
}

export const DELETION_GRACE_DAYS = 30;

export const DELETED = {
  profile: {
    title: N_("Profile and sign-in"),
    short: N_(
      "Your name, email, photo and bio, and your linked Apple or Google account.",
    ),
    body: N_(
      "Your name, email, username, photo, bio and location, your designer name, bio and bank details, and the Google or Apple account you signed in with.",
    ),
  },
  photos: {
    title: N_("Photos and measurements"),
    short: N_("Body photos, measurements and your 3D body model."),
    body: N_(
      "Every capture’s photos, your measurements, including the copy on each order you placed, and your 3D body model.",
    ),
  },
  activity: {
    title: N_("Posts and activity"),
    short: N_("Posts, stories, likes, saves, comments and who you follow."),
    body: N_(
      "Your looks and stories with their photos and videos, your live recordings, comments, likes, saves, reposts, follows and blocks, the reports you made, your notifications, your event replies and the events you hosted.",
    ),
  },
  messages: {
    title: N_("Messages you sent"),
    short: N_("Their words and photos are erased from every chat."),
    body: N_(
      "The words, photos and reactions of every message you sent are erased, and you leave every chat. The people you wrote to see that a message was deleted.",
    ),
  },
} as const satisfies Record<string, DeletionFact>;

export const KEPT = {
  records: {
    title: N_("Orders and payment records"),
    short: N_(
      "Orders, payments, payouts and sponsored post charges stay as records for as long as the law requires, without your address or measurements.",
    ),
    body: N_(
      "Orders you placed or received, with their amounts, dates and the country they were sent to, their payments and payouts, and the charges, receipts and ledger lines of sponsored posts you paid for, are kept as transaction records for as long as tax and company law require. On an order you placed, the recipient’s name, phone and address, your measurements, your notes and the tracking number are erased.",
    ),
  },
  anonymous: {
    title: N_("Deleted user on those records"),
    short: N_("On those records your account is an anonymous Deleted user."),
    body: N_(
      "If you have such records, your account stays on them as an anonymous record named Deleted user, which keeps nothing about you but the date the account was made.",
    ),
  },
  threads: {
    title: N_("Order messages"),
    short: N_("An order’s messages stay until 30 days after it closes."),
    body: N_(
      "Messages in an order’s thread stay with the order and are deleted 30 days after it closes.",
    ),
  },
  reports: {
    title: N_("Safety reports"),
    short: N_(
      "Reports others made about you stay as safety records, keeping your name, what they name and their evidence for no more than 30 days from the report.",
    ),
    body: N_(
      "Reports other people made about you stay as safety records. For its review, a report keeps your name, what it names and the copies it holds as evidence for no more than 30 days from the report, and then it stays without your name or what you posted.",
    ),
  },
  copies: {
    title: N_("Short-lived copies"),
    short: N_(
      "Server logs last up to 30 days, and deleted files stay in a recovery copy for up to 7 more days.",
    ),
    body: N_(
      "Server logs are kept for no more than 30 days, and deleted files stay in our storage provider’s recovery copy for up to 7 more days.",
    ),
  },
} as const satisfies Record<string, DeletionFact>;

/**
 * What is kept, as the Delete Account pane and the app screen say it: every
 * kept fact's short line, in order, so neither screen leaves one out.
 */
export const KEPT_NOTE = Object.values(KEPT)
  .map((fact) => fact.short)
  .join(" ");

/** Where both screens send a person for the full list of what is kept. */
export const KEPT_ANCHOR = "kept-heading";

/** How long saved capture photos are kept; the app's privacyRetentionBody opens with it. */
export const CAPTURE_PHOTOS_NOTE = N_(
  "Capture photos are deleted automatically 30 days after a session is saved.",
);

/** What withdrawing a request does to its measurement copy; the app's withdrawSheetBody. */
export const WITHDRAW_NOTE = N_(
  "The designer will be notified and your snapshot deleted after 30 days.",
);
