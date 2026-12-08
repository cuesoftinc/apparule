// Copy of the public support and account-deletion pages. What is deleted and
// kept is lib/account-deletion.ts, the one account of the retention sweep
// (api/common/internal/sweep/account_purge.go); the request and its grace are
// api/common/internal/service/signin.go (DeleteAccount, DeletionGrace) and the
// open-order block repository.ActiveMoney.
import { DELETED, DELETION_GRACE_DAYS, KEPT } from "@/lib/account-deletion";
import {
  DELETE_ACCOUNT_PATH,
  DELETE_ACCOUNT_SCREEN,
  HELP_CENTRE_URL,
  PRIVACY_NOTICE_URL,
  SUPPORT_EMAIL,
  TERMS_URL,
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
      icon: "user",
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
      icon: "send",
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
        title: "Help centre",
        body: "Guides and documentation for Apparule.",
        href: HELP_CENTRE_URL,
      },
      {
        title: "Delete your account",
        body: "How to delete your account, and what is deleted and kept.",
        href: DELETE_ACCOUNT_PATH,
      },
      {
        title: "Report a post or a message",
        body: "In the app, choose Report in the menu of any post, comment, story or message.",
      },
      {
        title: "Privacy notice",
        body: "What Apparule holds about you and why.",
        href: PRIVACY_NOTICE_URL,
      },
      {
        title: "Apparule terms",
        body: "The rules for using Apparule.",
        href: TERMS_URL,
      },
    ] satisfies PublicLink[],
  },
} as const;
