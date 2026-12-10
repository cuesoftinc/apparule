// Copy of the public support and account-deletion pages. What is deleted and
// kept is lib/account-deletion.ts, the one account of the retention sweep
// (api/common/internal/sweep/account_purge.go); the request and its grace are
// api/common/internal/service/signin.go (DeleteAccount, DeletionGrace) and the
// open-order block repository.ActiveMoney.
import { DELETED, DELETION_GRACE_DAYS, KEPT } from "@/lib/account-deletion";
import {
  CHILD_SAFETY_PATH,
  DELETE_ACCOUNT_PATH,
  DELETE_ACCOUNT_SCREEN,
  HELP_CENTRE_URL,
  PRIVACY_NOTICE_URL,
  SUPPORT_EMAIL,
  SUPPORT_PATH,
  TERMS_URL,
  privacyNoticeSection,
} from "@/lib/support";
import type { IconName } from "./parts";

export interface PublicFact {
  title: string;
  body: string;
}

export interface PublicLink {
  title: string;
  body: string;
  href?: string;
}

/** The labels the app shows on its way to deletion (mobile app_en.arb and the tab bar). */
export const APP_LABELS = {
  tab: "You",
  settings: "Settings",
  accountData: "Account and Data",
  deleteRow: "Delete Account",
  confirm: "Delete My Account",
  typed: "DELETE",
  download: "Download My Data",
} as const;

/** The labels the web shows on its way to deletion (NavRail, settings-nav, AccountDataPane, DeleteAccountPane). */
export const WEB_LABELS = {
  settings: "Settings",
  accountData: "Account and Data",
  deleteRow: "Delete Account",
  confirm: "Delete My Account",
  typed: "DELETE",
  download: "Download My Data",
} as const;

/** Sign in, then land on the web's Delete Account pane (a signed-in visitor goes straight there). */
export const OPEN_DELETE_HREF = `/signin?redirectTo=${encodeURIComponent(DELETE_ACCOUNT_SCREEN)}`;

export const DELETE_PAGE = {
  title: "Delete Your Apparule Account",
  description:
    "How to delete your Apparule account and its data in the app or on the web, what is deleted and what is kept.",
  header: {
    eyebrow: "Account and Data",
    title: "Delete Your Apparule Account",
    subtitle:
      "Apparule is a product of Cuesoft Inc. You can delete your account and the data it holds at any time, in the app or on the web.",
  },
  ways: [
    {
      icon: "settings",
      title: "In the App",
      body: "On your phone or tablet:",
      steps: [
        `Open Apparule and go to the ${APP_LABELS.tab} tab.`,
        `Tap ${APP_LABELS.settings}, then ${APP_LABELS.accountData}.`,
        `Tap ${APP_LABELS.deleteRow}, then ${APP_LABELS.confirm}.`,
        `Type ${APP_LABELS.typed} and tap ${APP_LABELS.confirm}.`,
      ],
    },
    {
      icon: "home",
      title: "On the Web",
      body: "In any browser:",
      steps: [
        "Sign in to Apparule on this site.",
        `Open ${WEB_LABELS.settings}, then ${WEB_LABELS.accountData}.`,
        `Choose ${WEB_LABELS.deleteRow}, then ${WEB_LABELS.confirm}.`,
        `Type ${WEB_LABELS.typed} and choose ${WEB_LABELS.confirm}.`,
      ],
      action: { label: "Open Delete Account", href: OPEN_DELETE_HREF },
    },
    {
      icon: "mail",
      title: "By Email",
      body: `No longer have the app, or can’t sign in? Email ${SUPPORT_EMAIL} from the address you sign in with and ask us to delete your account. We answer within one month.`,
      steps: [],
    },
  ] satisfies {
    icon: IconName;
    title: string;
    body: string;
    steps: string[];
    action?: { label: string; href: string };
  }[],
  next: {
    eyebrow: "After You Ask",
    title: "What Happens Next",
    facts: [
      {
        title: `Deleted after ${DELETION_GRACE_DAYS} days`,
        body: `Your account is deleted ${DELETION_GRACE_DAYS} days after you ask. Signing in before then cancels the deletion.`,
      },
      {
        title: "Open orders come first",
        body: "You can’t delete your account while an order is open or a payout is pending. Finish or cancel it first.",
      },
      {
        title: "Reports don’t delay it",
        body: "A report about your account or what you posted doesn’t delay the deletion. For its review, the report keeps your name, what it names and the copies it holds as evidence for no more than 30 days from the report, then stays without them.",
      },
      {
        title: "Apple sign-in is ended",
        body: "If you signed in with Apple, we also end Apparule’s access to your Apple ID.",
      },
      {
        title: "Keep a copy first",
        body: `To keep your data, choose ${APP_LABELS.download} in ${APP_LABELS.accountData} before you delete.`,
      },
    ] satisfies PublicFact[],
  },
  deleted: {
    title: "What Is Deleted",
    facts: Object.values(DELETED).map(({ title, body }) => ({ title, body })),
  },
  kept: {
    title: "What Is Kept",
    facts: Object.values(KEPT).map(({ title, body }) => ({ title, body })),
  },
  privacy: {
    lead: "The Apparule Privacy Notice explains what Apparule holds and why.",
    label: "Read the Privacy Notice",
    href: PRIVACY_NOTICE_URL,
  },
} as const;

export const SUPPORT_PAGE = {
  title: "Apparule Support",
  description:
    "Contact the team behind Apparule about your account, an order or the app, by email or phone.",
  header: {
    eyebrow: "Support",
    title: "Apparule Support",
    subtitle:
      "Apparule is a product of Cuesoft Inc. Write or call us about your account, an order or the app.",
  },
  email: {
    title: "Email Us",
    body: "Write from the address you sign in with, so we can find your account.",
  },
  phone: {
    title: "Call Us",
    body: "For Apparule questions and disputes.",
  },
  more: {
    eyebrow: "Account and Safety",
    title: "More Help",
    links: [
      {
        title: "Help Centre",
        body: "Guides and documentation for Apparule.",
        href: HELP_CENTRE_URL,
      },
      {
        title: "Delete Your Account",
        body: "How to delete your account, and what is deleted and kept.",
        href: DELETE_ACCOUNT_PATH,
      },
      {
        title: "Child Safety",
        body: "Our standards against child sexual abuse and exploitation, and how to report a concern.",
        href: CHILD_SAFETY_PATH,
      },
      {
        title: "Report a Post or a Message",
        body: "In the app, tap More (⋯) on a post, story or Reel, or press and hold a comment or a message.",
      },
      {
        title: "Privacy Notice",
        body: "What Apparule holds about you and why.",
        href: PRIVACY_NOTICE_URL,
      },
      {
        title: "Terms of Use",
        body: "The rules for using Apparule.",
        href: TERMS_URL,
      },
    ] satisfies PublicLink[],
  },
} as const;

// Copy of the child safety standards page (Google Play Child Safety
// Standards). Every product statement is read from the code that ships with
// it (ChildSafetyPage.test.tsx): the age step and the parent's approval
// (age_consent_screen.dart, parent_consent_screen.dart, glue_agebands.go,
// router/parent_consent.go, 0078_parent_consent.sql), the 13 to 17 rules
// (messaging.go, stories.go, social.go, ads_slots.go, live.go, events.go), the
// report and block paths (safety_sheets.dart, block_actions.dart,
// public_profile_screen.dart, live_viewer_screen.dart, chat_screen.dart,
// group_info_screen.dart, privacy_settings_screen.dart), what a report keeps
// (report_subjects.go), the upload gate (gate-kind.ts, moderation.client.ts)
// and the staff console's actions (ReportDetail.tsx, moderation.go
// staffActions). Each report way names the subject kinds it sends; every kind
// must have a staff action beyond dismiss.
export const CHILD_SAFETY_SECTIONS = {
  standards: "our-standards",
  who: "who-can-use-apparule",
  report: "how-to-report",
  reports: "what-we-do-with-reports",
  contact: "contact",
} as const;

export const CHILD_SAFETY_PAGE = {
  title: "Apparule Child Safety Standards",
  description:
    "Apparule’s standards against child sexual abuse and exploitation (CSAE), who can use Apparule, how to report a concern in the app and what we do with reports.",
  header: {
    eyebrow: "Child Safety",
    title: "Apparule Child Safety Standards",
    subtitle:
      "Apparule is a product of Cuesoft Inc., published on Google Play by Cuesoft. We do not tolerate child sexual abuse and exploitation (CSAE). This page sets out our standards, who can use Apparule, how to report a concern and what we do when you report.",
  },
  contents: {
    title: "On This Page",
    links: [
      {
        title: "Our Standards",
        body: "Zero tolerance for CSAE and what is prohibited.",
        href: `#${CHILD_SAFETY_SECTIONS.standards}`,
      },
      {
        title: "Who Can Use Apparule",
        body: "Ages, a parent or guardian’s approval and the protections for ages 13 to 17.",
        href: `#${CHILD_SAFETY_SECTIONS.who}`,
      },
      {
        title: "How to Report in the App",
        body: "Report a post, story, Reel, comment, live stream, event, message or profile, and block someone.",
        href: `#${CHILD_SAFETY_SECTIONS.report}`,
      },
      {
        title: "What We Do with Reports",
        body: "Review, removal, action on the account and reporting to the authorities.",
        href: `#${CHILD_SAFETY_SECTIONS.reports}`,
      },
      {
        title: "Contact",
        body: "Our child safety point of contact.",
        href: `#${CHILD_SAFETY_SECTIONS.contact}`,
      },
    ] satisfies PublicLink[],
  },
  standards: {
    eyebrow: "Zero Tolerance",
    title: "Our Standards",
    subtitle:
      "Apparule has zero tolerance for child sexual abuse and exploitation. All of the following is prohibited everywhere in Apparule: in posts, stories, Reels, live streams, events, comments, messages and profiles.",
    facts: [
      {
        title: "Child sexual abuse material (CSAM)",
        body: "Any image, video or text that shows or describes the sexual abuse or exploitation of a child, including drawn, edited or computer-made material, and any link to it, request for it or trade in it.",
      },
      {
        title: "Sexualising children",
        body: "Content that sexualises a person under 18, including sexual comments about a child’s body or clothes.",
      },
      {
        title: "Grooming",
        body: "Contacting a child to build trust for sexual contact or exploitation, or asking a child for sexual images.",
      },
      {
        title: "Sextortion and trafficking",
        body: "Threatening a child to get images, money or contact, and offering, buying or arranging access to a child.",
      },
    ] satisfies PublicLink[],
  },
  who: {
    eyebrow: "Ages and Protections",
    title: "Who Can Use Apparule",
    subtitle:
      "Apparule is for people 13 and over. If you are 13 to 17, a parent or guardian must agree before you can use Apparule.",
    ages: {
      title: "Ages",
      facts: [
        {
          title: "Not for anyone under 13",
          body: "The age question has no choice below 13. If we learn that an account belongs to someone under 13, we suspend it.",
        },
        {
          title: "A parent or guardian approves 13 to 17",
          body: "Choosing 13 to 17 asks for a parent or guardian’s email, and we email them a link to approve the account. Until they approve, the account can’t use Apparule: it opens only on its Parent Approval screen, and no one else can see it.",
        },
        {
          title: "They can withdraw their approval",
          body: "A parent or guardian who approved can withdraw it at any time from the same link. The account goes back to its Parent Approval screen, and a new link can go only to them.",
        },
        {
          title: "If they decline or the link runs out",
          body: "The account stays on its Parent Approval screen, and a new link can be sent from there. After a decline, it can go only to the parent or guardian who declined.",
        },
        {
          title: "An under 18 account stays one",
          body: "An account that answered 13 to 17 can’t change itself to 18 or older.",
        },
      ] satisfies PublicFact[],
    },
    protections: {
      title: "Protections for Ages 13 to 17",
      facts: [
        {
          title: "No chats from 18 or older accounts they don’t follow",
          body: "An account that answered 18 or older can’t start a chat with them unless they follow that account or share an order with them.",
        },
        {
          title: "No group chats from strangers",
          body: "No one they don’t follow or share an order with can add them to a group chat.",
        },
        {
          title: "Left out of message search and suggestions",
          body: "An account that answered 18 or older can’t find them by name when starting a message, and they never appear in suggested designers.",
        },
        {
          title: "Stories for followers only",
          body: "Their stories are seen only by their followers.",
        },
        {
          title: "No ads, live hosting or venues",
          body: "They are never shown sponsored posts, can’t advertise or host a live stream, and can’t set a venue on an event.",
        },
      ] satisfies PublicFact[],
    },
  },
  report: {
    eyebrow: "In the App",
    title: "How to Report in the App",
    subtitle:
      "You can report a post, story, Reel, comment, live stream, event, message or profile without leaving the app. Your report is private, and only our moderation staff see it.",
    ways: [
      {
        icon: "shirt",
        title: "A Post, Story or Reel",
        body: "On a post in the feed, a story, or a Reel in the Reels tab:",
        steps: [
          "Tap More (⋯) on the post, story or Reel.",
          "On a post, choose Report Post.",
          "Choose the reason that fits best.",
          "Tap Submit Report.",
        ],
        kinds: ["post", "story", "reel"],
      },
      {
        icon: "pencil",
        title: "A Comment",
        body: "Under a post or a Reel, or in a live stream’s chat:",
        steps: [
          "Press and hold the comment.",
          "Choose the reason that fits best.",
          "Tap Submit Report.",
        ],
        kinds: ["comment", "live_comment"],
      },
      {
        icon: "camera",
        title: "A Live Stream or Event",
        body: "On a live stream or an event page:",
        steps: [
          "Tap More (⋯) at the top of the screen.",
          "Choose the reason that fits best.",
          "Tap Submit Report.",
        ],
        kinds: ["live", "event"],
      },
      {
        icon: "send",
        title: "A Message or Person",
        body: "Start from whichever fits:",
        options: [
          "On their profile, tap More (⋯) and choose Report Profile.",
          "In a chat, press and hold a message and choose Report.",
          "On a tablet, in a group you don’t own, open Group Info, tap More (⋯) next to the person and choose Report.",
        ],
        then: "Then:",
        steps: ["Choose the reason that fits best.", "Tap Submit Report."],
        kinds: ["message", "account"],
      },
      {
        icon: "block",
        title: "Block Someone",
        body: "A blocked account can’t message you, see your stories or find your profile, and isn’t told. What they posted leaves your screens at once. Block them from whichever fits:",
        options: [
          "On their profile, tap More (⋯) and choose Block (followed by their @handle).",
          "After a report, tap Block (followed by their name) when the Report sent sheet offers it.",
          "In a one-to-one chat, open More options (⋯) and choose Block.",
        ],
        then: "To unblock, open Settings, then Account and Data, Privacy and Consent and Blocked Accounts.",
        steps: [],
        kinds: [],
      },
    ] satisfies {
      icon: IconName;
      title: string;
      body: string;
      /** Other places to start, one of which is taken: never numbered. */
      options?: string[];
      /** The line after the options: the lead of the numbered steps, or a separate task. */
      then?: string;
      /** One sequence, every step taken in order. */
      steps: string[];
      kinds: string[];
    }[],
    reason: {
      title: "If It Involves a Child",
      body: "Choose Nudity or sexual content as the reason, then email our child safety point of contact with what you saw and where.",
    },
  },
  reports: {
    eyebrow: "After You Report",
    title: "What We Do with Reports",
    facts: [
      {
        title: "Unsafe images are stopped at upload",
        body: "Every photo and video in a post, story, Reel or ad, and every event and live cover, is checked before it is stored. Nudity and sexual content is refused, and if the check can’t run, the upload is refused too.",
      },
      {
        title: "What you report is kept",
        body: "When you report something, a copy of what staff need to review it is kept for up to 30 days, even if it is deleted afterwards: the reported message and the ones around it, a story’s photo or video, a live stream’s recording when there is one, and the first picture of a post or Reel.",
      },
      {
        title: "Every report is reviewed",
        body: "Our moderation staff review every report made in the ways above and decide what happens to what was reported and to the account behind it.",
      },
      {
        title: "We take it down and act on the account",
        body: "Staff hide the post, Reel, comment, story or event, end the live stream, stop the account from messaging or suspend it. An account that shares child sexual abuse material is suspended for good.",
      },
      {
        title: "We report it to the authorities",
        body: "We report apparent child sexual abuse material and exploitation to the relevant authorities and child protection organisations as the law requires.",
      },
    ] satisfies PublicFact[],
  },
  contact: {
    eyebrow: "Point of Contact",
    title: "Contact",
    card: {
      title: "Child Safety Point of Contact",
      body: "Cuesoft’s child safety point of contact for Apparule answers questions about these standards and takes reports from anyone, with or without an account.",
    },
    emergency: {
      title: "A Child in Danger",
      body: "If a child is in immediate danger, call your local emergency number or the police first, then tell us.",
    },
    related: "Related Pages",
    links: [
      {
        title: "Terms of Use",
        body: "The rules for using Apparule, including what you may post.",
        href: TERMS_URL,
      },
      {
        title: "Privacy Notice",
        body: "What Apparule holds about you and why, including for under 18s.",
        href: PRIVACY_NOTICE_URL,
      },
      {
        title: "Apparule Support",
        body: "Help with an account, an order or the app.",
        href: SUPPORT_PATH,
      },
    ] satisfies PublicLink[],
  },
} as const;

export const PRIVACY_SECTIONS = {
  collected: "what-we-collect",
  photos: "photos-and-measurements",
  rights: "your-rights",
} as const;

/** The days a saved capture's photos are kept (api CaptureRetention). */
export const PHOTO_RETENTION_DAYS = 30;

// The privacy section: a short reading of the Apparule Privacy Notice, which
// stays the full text (privacy.cuesoft.io/apparule). Every figure and promise
// is the notice's, and each part links to its own section there.
export const PRIVACY_PAGE = {
  title: "Apparule Privacy",
  description:
    "What Apparule collects, who sees your measurements, how long photos are kept and how to use your rights.",
  header: {
    eyebrow: "Privacy",
    title: "Apparule Privacy",
    subtitle: `Apparule is a product of Cuesoft Inc. This is a short reading of the Apparule Privacy Notice, which is the full text. Cuesoft is the controller of what Apparule holds, and you can reach us at ${SUPPORT_EMAIL}.`,
  },
  collected: {
    eyebrow: "What We Collect",
    title: "Only What Each Feature Needs",
    subtitle:
      "Some details are required to run your account; the rest you choose to add.",
    facts: [
      {
        title: "Signing In",
        body: "Your Google or Apple account details, or your email address for a code, and a username. Required: without them there is no account.",
      },
      {
        title: "Your Age Band",
        body: "13 to 17, or 18 and over. We keep only the band and when you chose it, never your date of birth.",
      },
      {
        title: "Photos and Height for a Capture",
        body: "A front and a side photo and your height, only after your consent. You can enter measurements by hand instead.",
      },
      {
        title: "Profile, Posts, Comments and Messages",
        body: "Optional: a display name, bio, profile photo and location, and whatever you post or send.",
      },
      {
        title: "Delivery Details and Payouts",
        body: "Delivery details are needed to place an order, and a bank account only for a designer who wants to be paid.",
      },
    ],
  },
  photos: {
    eyebrow: "Photos and Measurements",
    title: "Your Body Photos Stay Yours",
    subtitle:
      "Photos and measurements are sensitive, so we ask for your explicit consent before your first capture and use them only to measure you.",
    sees: {
      title: "Who Sees Your Measurements",
      facts: [
        {
          title: "Only You",
          body: "Your vault is private. Your photos are never shown to anyone else.",
        },
        {
          title: "A Designer You Commission",
          body: "They receive a fixed copy of the measurements you attach to that order, never your photos.",
        },
        {
          title: "The Share Button",
          body: "It builds a text of your latest measurements that you paste wherever you choose. Apparule sends it nowhere itself.",
        },
        {
          title: "Improving the Measurement Model",
          body: "Your photos and measurements are used to measure you and for nothing else, unless you switch on a separate opt-in that lets us use them to improve the model. It is off unless you switch it on, and you can switch it off at any time, after which what you gave is removed from our training data.",
        },
      ],
    },
    retention: {
      title: "How Long Photos Are Kept",
      facts: [
        {
          title: "Saved Captures",
          body: `The photos of a saved capture are deleted ${PHOTO_RETENTION_DAYS} days after you save it. Your measurements stay until you delete them or your account.`,
        },
        {
          title: "Captures You Do Not Save",
          body: "A capture you do not save, or one that fails, is deleted with its photos within 24 hours.",
        },
        {
          title: "Orders and Deleted Files",
          body: `The copy attached to an order is erased ${PHOTO_RETENTION_DAYS} days after a withdrawn or declined order closes, and when you delete your account. Deleted files remain in our storage provider’s recovery copy for up to 7 more days.`,
        },
      ],
    },
  },
  rights: {
    eyebrow: "Your Rights",
    title: "Export, Delete or Ask",
    subtitle: `You can download your data and delete your account yourself. For anything else, email ${SUPPORT_EMAIL}; we answer within one month.`,
    links: [
      {
        title: "Download My Data",
        body: "Export your account, captures, orders, consent records and saved posts from Settings, then Account and Data.",
      },
      {
        title: "Delete Your Account",
        body: `The steps, what is deleted and what is kept. The account is deleted ${DELETION_GRACE_DAYS} days after you ask, and signing in before then cancels it.`,
        href: DELETE_ACCOUNT_PATH,
      },
      {
        title: "Your Rights in the Notice",
        body: "Every right, and how to exercise it, including for a minor.",
        href: privacyNoticeSection("your-rights-in-apparule"),
      },
      {
        title: "Complaints, Terms and Contact",
        body: "How to complain to your supervisory authority, the Terms and who to write to.",
        href: privacyNoticeSection("complaints-terms-and-contact"),
      },
    ],
  },
  notice: {
    title: "The Full Privacy Notice",
    body: "The complete text, including the legal basis for each use of your data, where it is held and how we protect it.",
    href: PRIVACY_NOTICE_URL,
  },
} as const;
