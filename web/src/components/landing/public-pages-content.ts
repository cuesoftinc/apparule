// Copy of the public support and account-deletion pages. What is deleted and
// kept is lib/account-deletion.ts, the one account of the retention sweep
// (api/common/internal/sweep/account_purge.go); the request and its grace are
// api/common/internal/service/signin.go (DeleteAccount, DeletionGrace) and the
// open-order block repository.ActiveMoney.
import { DELETED, DELETION_GRACE_DAYS, KEPT } from "@/lib/account-deletion";
import { N_ } from "@/i18n/marker";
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
  title: N_("Delete Your Apparule Account"),
  description: N_(
    "How to delete your Apparule account and its data in the app or on the web, what is deleted and what is kept.",
  ),
  header: {
    eyebrow: N_("Account and Data"),
    title: N_("Delete Your Apparule Account"),
    subtitle: N_(
      "Apparule is a product of Cuesoft Inc. You can delete your account and the data it holds at any time, in the app or on the web.",
    ),
  },
  ways: [
    {
      icon: "settings",
      title: N_("In the App"),
      body: N_("On your phone or tablet:"),
      steps: [
        N_(`Open Apparule and go to the ${APP_LABELS.tab} tab.`),
        N_(`Tap ${APP_LABELS.settings}, then ${APP_LABELS.accountData}.`),
        N_(`Tap ${APP_LABELS.deleteRow}, then ${APP_LABELS.confirm}.`),
        N_(`Type ${APP_LABELS.typed} and tap ${APP_LABELS.confirm}.`),
      ],
    },
    {
      icon: "home",
      title: N_("On the Web"),
      body: N_("In any browser:"),
      steps: [
        N_("Sign in to Apparule on this site."),
        N_(`Open ${WEB_LABELS.settings}, then ${WEB_LABELS.accountData}.`),
        N_(`Choose ${WEB_LABELS.deleteRow}, then ${WEB_LABELS.confirm}.`),
        N_(`Type ${WEB_LABELS.typed} and choose ${WEB_LABELS.confirm}.`),
      ],
      action: { label: N_("Open Delete Account"), href: OPEN_DELETE_HREF },
    },
    {
      icon: "mail",
      title: N_("By Email"),
      body: N_(
        `No longer have the app, or can’t sign in? Email ${SUPPORT_EMAIL} from the address you sign in with and ask us to delete your account. We answer within one month.`,
      ),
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
    eyebrow: N_("After You Ask"),
    title: N_("What Happens Next"),
    facts: [
      {
        title: N_(`Deleted after ${DELETION_GRACE_DAYS} days`),
        body: N_(
          `Your account is deleted ${DELETION_GRACE_DAYS} days after you ask. Signing in before then cancels the deletion.`,
        ),
      },
      {
        title: N_("Open orders come first"),
        body: N_(
          "You can’t delete your account while an order is open or a payout is pending. Finish or cancel it first.",
        ),
      },
      {
        title: N_("Reports don’t delay it"),
        body: N_(
          "A report about your account or what you posted doesn’t delay the deletion. For its review, the report keeps your name, what it names and the copies it holds as evidence for no more than 30 days from the report, then stays without them.",
        ),
      },
      {
        title: N_("Apple sign-in is ended"),
        body: N_(
          "If you signed in with Apple, we also end Apparule’s access to your Apple ID.",
        ),
      },
      {
        title: N_("Keep a copy first"),
        body: N_(
          `To keep your data, choose ${APP_LABELS.download} in ${APP_LABELS.accountData} before you delete.`,
        ),
      },
    ] satisfies PublicFact[],
  },
  deleted: {
    title: N_("What Is Deleted"),
    facts: Object.values(DELETED).map(({ title, body }) => ({ title, body })),
  },
  kept: {
    title: N_("What Is Kept"),
    facts: Object.values(KEPT).map(({ title, body }) => ({ title, body })),
  },
  privacy: {
    lead: N_(
      "The Apparule Privacy Notice explains what Apparule holds and why.",
    ),
    label: N_("Read the Privacy Notice"),
    href: PRIVACY_NOTICE_URL,
  },
} as const;

export const SUPPORT_PAGE = {
  title: N_("Apparule Support"),
  description: N_(
    "Contact the team behind Apparule about your account, an order or the app, by email or phone.",
  ),
  header: {
    eyebrow: N_("Support"),
    title: N_("Apparule Support"),
    subtitle: N_(
      "Apparule is a product of Cuesoft Inc. Write or call us about your account, an order or the app.",
    ),
  },
  email: {
    title: N_("Email Us"),
    body: N_(
      "Write from the address you sign in with, so we can find your account.",
    ),
  },
  phone: {
    title: N_("Call Us"),
    body: N_("For Apparule questions and disputes."),
  },
  more: {
    eyebrow: N_("Account and Safety"),
    title: N_("More Help"),
    links: [
      {
        title: N_("Help Centre"),
        body: N_("Guides and documentation for Apparule."),
        href: HELP_CENTRE_URL,
      },
      {
        title: N_("Delete Your Account"),
        body: N_("How to delete your account, and what is deleted and kept."),
        href: DELETE_ACCOUNT_PATH,
      },
      {
        title: N_("Child Safety"),
        body: N_(
          "Our standards against child sexual abuse and exploitation, and how to report a concern.",
        ),
        href: CHILD_SAFETY_PATH,
      },
      {
        title: N_("Report a Post or a Message"),
        body: N_(
          "In the app, tap More (⋯) on a post, story or Reel, or press and hold a comment or a message.",
        ),
      },
      {
        title: N_("Privacy Notice"),
        body: N_("What Apparule holds about you and why."),
        href: PRIVACY_NOTICE_URL,
      },
      {
        title: N_("Terms of Use"),
        body: N_("The rules for using Apparule."),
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
  title: N_("Apparule Child Safety Standards"),
  description: N_(
    "Apparule’s standards against child sexual abuse and exploitation (CSAE), who can use Apparule, how to report a concern in the app and what we do with reports.",
  ),
  header: {
    eyebrow: N_("Child Safety"),
    title: N_("Apparule Child Safety Standards"),
    subtitle: N_(
      "Apparule is a product of Cuesoft Inc., published on Google Play by Cuesoft. We do not tolerate child sexual abuse and exploitation (CSAE). This page sets out our standards, who can use Apparule, how to report a concern and what we do when you report.",
    ),
  },
  contents: {
    title: N_("On This Page"),
    links: [
      {
        title: N_("Our Standards"),
        body: N_("Zero tolerance for CSAE and what is prohibited."),
        href: `#${CHILD_SAFETY_SECTIONS.standards}`,
      },
      {
        title: N_("Who Can Use Apparule"),
        body: N_(
          "Ages, a parent or guardian’s approval and the protections for ages 13 to 17.",
        ),
        href: `#${CHILD_SAFETY_SECTIONS.who}`,
      },
      {
        title: N_("How to Report in the App"),
        body: N_(
          "Report a post, story, Reel, comment, live stream, event, message or profile, and block someone.",
        ),
        href: `#${CHILD_SAFETY_SECTIONS.report}`,
      },
      {
        title: N_("What We Do with Reports"),
        body: N_(
          "Review, removal, action on the account and reporting to the authorities.",
        ),
        href: `#${CHILD_SAFETY_SECTIONS.reports}`,
      },
      {
        title: N_("Contact"),
        body: N_("Our child safety point of contact."),
        href: `#${CHILD_SAFETY_SECTIONS.contact}`,
      },
    ] satisfies PublicLink[],
  },
  standards: {
    eyebrow: N_("Zero Tolerance"),
    title: N_("Our Standards"),
    subtitle: N_(
      "Apparule has zero tolerance for child sexual abuse and exploitation. All of the following is prohibited everywhere in Apparule: in posts, stories, Reels, live streams, events, comments, messages and profiles.",
    ),
    facts: [
      {
        title: N_("Child sexual abuse material (CSAM)"),
        body: N_(
          "Any image, video or text that shows or describes the sexual abuse or exploitation of a child, including drawn, edited or computer-made material, and any link to it, request for it or trade in it.",
        ),
      },
      {
        title: N_("Sexualising children"),
        body: N_(
          "Content that sexualises a person under 18, including sexual comments about a child’s body or clothes.",
        ),
      },
      {
        title: N_("Grooming"),
        body: N_(
          "Contacting a child to build trust for sexual contact or exploitation, or asking a child for sexual images.",
        ),
      },
      {
        title: N_("Sextortion and trafficking"),
        body: N_(
          "Threatening a child to get images, money or contact, and offering, buying or arranging access to a child.",
        ),
      },
    ] satisfies PublicLink[],
  },
  who: {
    eyebrow: N_("Ages and Protections"),
    title: N_("Who Can Use Apparule"),
    subtitle: N_(
      "Apparule is for people 13 and over. If you are 13 to 17, a parent or guardian must agree before you can use Apparule.",
    ),
    ages: {
      title: N_("Ages"),
      facts: [
        {
          title: N_("Not for anyone under 13"),
          body: N_(
            "The age question has an under 13 choice, which is refused and stores nothing. If we learn that an account belongs to someone under 13, we suspend it.",
          ),
        },
        {
          title: N_("A parent or guardian approves 13 to 17"),
          body: N_(
            "Choosing 13 to 17 asks for a parent or guardian’s name and email, and we email them a link to approve the account. Until they approve, the account can’t use Apparule: it opens only on its Parent Approval screen, and no one else can see it.",
          ),
        },
        {
          title: N_("They can withdraw their approval"),
          body: N_(
            "A parent or guardian who approved can withdraw it at any time from the same link. The account goes back to its Parent Approval screen, and a new link can go only to them.",
          ),
        },
        {
          title: N_("If they decline or the link runs out"),
          body: N_(
            "The account stays on its Parent Approval screen, and a new link can be sent from there. After a decline, it can go only to the parent or guardian who declined.",
          ),
        },
        {
          title: N_("An under 18 account stays one"),
          body: N_(
            "An account that answered 13 to 17 can’t change itself to 18 or older.",
          ),
        },
      ] satisfies PublicFact[],
    },
    protections: {
      title: N_("Protections for Ages 13 to 17"),
      facts: [
        {
          title: N_("No chats from 18 or older accounts they don’t follow"),
          body: N_(
            "An account that answered 18 or older can’t start a chat with them unless they follow that account or share an order with them.",
          ),
        },
        {
          title: N_("No group chats from strangers"),
          body: N_(
            "No one they don’t follow or share an order with can add them to a group chat.",
          ),
        },
        {
          title: N_("Left out of message search and suggestions"),
          body: N_(
            "An account that answered 18 or older can’t find them by name when starting a message, and they never appear in suggested designers.",
          ),
        },
        {
          title: N_("Stories for followers only"),
          body: N_("Their stories are seen only by their followers."),
        },
        {
          title: N_("No ads, live hosting or venues"),
          body: N_(
            "They are never shown sponsored posts, can’t advertise or host a live stream, and can’t set a venue on an event.",
          ),
        },
      ] satisfies PublicFact[],
    },
  },
  report: {
    eyebrow: N_("In the App"),
    title: N_("How to Report in the App"),
    subtitle: N_(
      "You can report a post, story, Reel, comment, live stream, event, message or profile without leaving the app. Your report is private, and only our moderation staff see it.",
    ),
    ways: [
      {
        icon: "shirt",
        title: N_("A Post, Story or Reel"),
        body: N_("On a post in the feed, a story, or a Reel in the Reels tab:"),
        steps: [
          N_("Tap More (⋯) on the post, story or Reel."),
          N_("On a post, choose Report Post."),
          N_("Choose the reason that fits best."),
          N_("Tap Submit Report."),
        ],
        kinds: ["post", "story", "reel"],
      },
      {
        icon: "pencil",
        title: N_("A Comment"),
        body: N_("Under a post or a Reel, or in a live stream’s chat:"),
        steps: [
          N_("Press and hold the comment."),
          N_("Choose the reason that fits best."),
          N_("Tap Submit Report."),
        ],
        kinds: ["comment", "live_comment"],
      },
      {
        icon: "camera",
        title: N_("A Live Stream or Event"),
        body: N_("On a live stream or an event page:"),
        steps: [
          N_("Tap More (⋯) at the top of the screen."),
          N_("Choose the reason that fits best."),
          N_("Tap Submit Report."),
        ],
        kinds: ["live", "event"],
      },
      {
        icon: "send",
        title: N_("A Message or Person"),
        body: N_("Start from whichever fits:"),
        options: [
          N_("On their profile, tap More (⋯) and choose Report Profile."),
          N_("In a chat, press and hold a message and choose Report."),
          N_(
            "On a tablet, in a group you don’t own, open Group Info, tap More (⋯) next to the person and choose Report.",
          ),
        ],
        then: N_("Then:"),
        steps: [
          N_("Choose the reason that fits best."),
          N_("Tap Submit Report."),
        ],
        kinds: ["message", "account"],
      },
      {
        icon: "block",
        title: N_("Block Someone"),
        body: N_(
          "A blocked account can’t message you, see your stories or find your profile, and isn’t told. What they posted leaves your screens at once. Block them from whichever fits:",
        ),
        options: [
          N_(
            "On their profile, tap More (⋯) and choose Block (followed by their @handle).",
          ),
          N_(
            "After a report, tap Block (followed by their name) when the Report sent sheet offers it.",
          ),
          N_("In a one-to-one chat, open More options (⋯) and choose Block."),
        ],
        then: N_(
          "To unblock, open Settings, then Account and Data, Privacy and Consent and Blocked Accounts.",
        ),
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
      title: N_("If It Involves a Child"),
      body: N_(
        "Choose Nudity or sexual content as the reason, then email our child safety point of contact with what you saw and where.",
      ),
    },
  },
  reports: {
    eyebrow: N_("After You Report"),
    title: N_("What We Do with Reports"),
    facts: [
      {
        title: N_("Unsafe images are stopped at upload"),
        body: N_(
          "Every photo and video in a post, story, Reel or ad, and every event and live cover, is checked before it is stored. Nudity and sexual content is refused, and if the check can’t run, the upload is refused too.",
        ),
      },
      {
        title: N_("What you report is kept"),
        body: N_(
          "When you report something, a copy of what staff need to review it is kept for up to 30 days, even if it is deleted afterwards: the reported message and the ones around it, a story’s photo or video, a live stream’s recording when there is one, and the first picture of a post or Reel.",
        ),
      },
      {
        title: N_("Every report is reviewed"),
        body: N_(
          "Our moderation staff review every report made in the ways above and decide what happens to what was reported and to the account behind it.",
        ),
      },
      {
        title: N_("We take it down and act on the account"),
        body: N_(
          "Staff hide the post, Reel, comment, story or event, end the live stream, stop the account from messaging or suspend it. An account that shares child sexual abuse material is suspended for good.",
        ),
      },
      {
        title: N_("We report it to the authorities"),
        body: N_(
          "We report apparent child sexual abuse material and exploitation to the relevant authorities and child protection organisations as the law requires.",
        ),
      },
    ] satisfies PublicFact[],
  },
  contact: {
    eyebrow: N_("Point of Contact"),
    title: N_("Contact"),
    card: {
      title: N_("Child Safety Point of Contact"),
      body: N_(
        "Cuesoft’s child safety point of contact for Apparule answers questions about these standards and takes reports from anyone, with or without an account.",
      ),
    },
    emergency: {
      title: N_("A Child in Danger"),
      body: N_(
        "If a child is in immediate danger, call your local emergency number or the police first, then tell us.",
      ),
    },
    related: N_("Related Pages"),
    links: [
      {
        title: N_("Terms of Use"),
        body: N_("The rules for using Apparule, including what you may post."),
        href: TERMS_URL,
      },
      {
        title: N_("Privacy Notice"),
        body: N_(
          "What Apparule holds about you and why, including for under 18s.",
        ),
        href: PRIVACY_NOTICE_URL,
      },
      {
        title: N_("Apparule Support"),
        body: N_("Help with an account, an order or the app."),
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
  title: N_("Apparule Privacy"),
  description: N_(
    "What Apparule collects, who sees your measurements, how long photos are kept and how to use your rights.",
  ),
  header: {
    eyebrow: N_("Privacy"),
    title: N_("Apparule Privacy"),
    subtitle: N_(
      `Apparule is a product of Cuesoft Inc. This is a short reading of the Apparule Privacy Notice, which is the full text. Cuesoft is the controller of what Apparule holds, and you can reach us at ${SUPPORT_EMAIL}.`,
    ),
  },
  collected: {
    eyebrow: N_("What We Collect"),
    title: N_("Only What Each Feature Needs"),
    subtitle: N_(
      "Some details are required to run your account; the rest you choose to add.",
    ),
    facts: [
      {
        title: N_("Signing In"),
        body: N_(
          "Your Google or Apple account details, or your email address for a code, and a username. Required: without them there is no account.",
        ),
      },
      {
        title: N_("Your Age Band"),
        body: N_(
          "13 to 17, or 18 and over. We keep only the band and when you chose it, never your date of birth.",
        ),
      },
      {
        title: N_("Photos and Height for a Capture"),
        body: N_(
          "A front and a side photo and your height, only after your consent. You can enter measurements by hand instead.",
        ),
      },
      {
        title: N_("Profile, Posts, Comments and Messages"),
        body: N_(
          "Optional: a display name, bio, profile photo and location, and whatever you post or send.",
        ),
      },
      {
        title: N_("Delivery Details and Payouts"),
        body: N_(
          "Delivery details are needed to place an order, and a bank account only for a designer who wants to be paid.",
        ),
      },
    ],
  },
  photos: {
    eyebrow: N_("Photos and Measurements"),
    title: N_("Your Body Photos Stay Yours"),
    subtitle: N_(
      "Photos and measurements are sensitive, so we ask for your explicit consent before your first capture and use them only to measure you.",
    ),
    sees: {
      title: N_("Who Sees Your Measurements"),
      facts: [
        {
          title: N_("Only You"),
          body: N_(
            "Your vault is private. Your photos are never shown to anyone else.",
          ),
        },
        {
          title: N_("A Designer You Commission"),
          body: N_(
            "They receive a fixed copy of the measurements you attach to that order, never your photos.",
          ),
        },
        {
          title: N_("The Share Button"),
          body: N_(
            "It builds a text of your latest measurements that you paste wherever you choose. Apparule sends it nowhere itself.",
          ),
        },
        {
          title: N_("Improving the Measurement Model"),
          body: N_(
            "Your photos and measurements are used to measure you and for nothing else, unless you switch on a separate opt-in that lets us use them to improve the model. It is off unless you switch it on, and you can switch it off at any time, after which what you gave is removed from our training data.",
          ),
        },
      ],
    },
    retention: {
      title: N_("How Long Photos Are Kept"),
      facts: [
        {
          title: N_("Saved Captures"),
          body: N_(
            `The photos of a saved capture are deleted ${PHOTO_RETENTION_DAYS} days after you save it. Your measurements stay until you delete them or your account.`,
          ),
        },
        {
          title: N_("Captures You Do Not Save"),
          body: N_(
            "A capture you do not save, or one that fails, is deleted with its photos within 24 hours.",
          ),
        },
        {
          title: N_("Orders and Deleted Files"),
          body: N_(
            `The copy attached to an order is erased ${PHOTO_RETENTION_DAYS} days after a withdrawn or declined order closes, and when you delete your account. Deleted files remain in our storage provider’s recovery copy for up to 7 more days.`,
          ),
        },
      ],
    },
  },
  rights: {
    eyebrow: N_("Your Rights"),
    title: N_("Export, Delete or Ask"),
    subtitle: N_(
      `You can download your data and delete your account yourself. For anything else, email ${SUPPORT_EMAIL}; we answer within one month.`,
    ),
    links: [
      {
        title: N_("Download My Data"),
        body: N_(
          "Export your account, captures, orders, consent records and saved posts from Settings, then Account and Data.",
        ),
      },
      {
        title: N_("Delete Your Account"),
        body: N_(
          `The steps, what is deleted and what is kept. The account is deleted ${DELETION_GRACE_DAYS} days after you ask, and signing in before then cancels it.`,
        ),
        href: DELETE_ACCOUNT_PATH,
      },
      {
        title: N_("Your Rights in the Notice"),
        body: N_("Every right, and how to exercise it, including for a minor."),
        href: privacyNoticeSection("your-rights-in-apparule"),
      },
      {
        title: N_("Complaints, Terms and Contact"),
        body: N_(
          "How to complain to your supervisory authority, the Terms and who to write to.",
        ),
        href: privacyNoticeSection("complaints-terms-and-contact"),
      },
    ],
  },
  notice: {
    title: N_("The Full Privacy Notice"),
    body: N_(
      "The complete text, including the legal basis for each use of your data, where it is held and how we protect it.",
    ),
    href: PRIVACY_NOTICE_URL,
  },
} as const;
