// Copy of the public support and account-deletion pages. Every statement
// about deletion follows the API: the request and its 30-day grace
// (api/common/internal/service/signin.go DeleteAccount, DeletionGrace), the
// open-order block (repository.ActiveMoney), the purge or anonymising sweep
// and the Apple revocation (api/common/internal/sweep/sweep.go).
import {
  DELETE_ACCOUNT_PATH,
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
        "Open Apparule and go to the You tab.",
        "Tap Settings, then Account and Data.",
        "Tap Delete Account, then Delete My Account.",
        "Type DELETE and tap Delete My Account.",
      ],
    },
    {
      icon: "home",
      title: "On the Web",
      body: "In any browser:",
      steps: [
        "Sign in to Apparule on this site.",
        "Open Settings, then Account and Data.",
        "Choose Delete Account, then Delete My Account.",
        "Type DELETE and choose Delete My Account.",
      ],
      action: "Open Delete Account",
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
    action?: string;
  }[],
  next: {
    eyebrow: "After You Ask",
    title: "What Happens Next",
    facts: [
      {
        title: "Deleted after 30 days",
        body: "Your account is deleted 30 days after you ask. Signing in before then cancels the deletion.",
      },
      {
        title: "Open orders come first",
        body: "You can’t delete your account while an order is open or a payout is pending. Finish or cancel it first.",
      },
      {
        title: "Apple sign-in is ended",
        body: "If you signed in with Apple, we also end Apparule’s access to your Apple ID.",
      },
      {
        title: "Keep a copy first",
        body: "To keep your data, choose Download My Data in Account and Data before you delete.",
      },
    ] satisfies PublicFact[],
  },
  deleted: {
    title: "What Is Deleted",
    facts: [
      {
        title: "Your profile and sign-in",
        body: "Your name, email, username, photo and location, and the Google or Apple account linked to it.",
      },
      {
        title: "Your body photos and measurements",
        body: "Every capture’s photos, your measurements and your 3D body.",
      },
      {
        title: "Your posts",
        body: "The looks you posted as a designer.",
      },
      {
        title: "Your activity, if you never ordered",
        body: "If you never placed or received an order, your stories, comments, likes, saves, reposts, follows, blocks, reports, notifications and event replies go too.",
      },
    ] satisfies PublicFact[],
  },
  kept: {
    title: "What Is Kept",
    facts: [
      {
        title: "Orders and payment records",
        body: "Orders you placed or received, with their delivery details, measurement copy, payments and payouts, are kept as transaction records for as long as tax and company law require.",
      },
      {
        title: "An anonymous account, if you ordered",
        body: "If you placed or received an order, your account stays as an anonymous record named Deleted user, and your comments, likes, follows and messages stay under that name.",
      },
      {
        title: "Messages in other people’s chats",
        body: "Messages you sent stay in the chats of the people you sent them to.",
      },
      {
        title: "Short-lived copies",
        body: "Server logs are kept for no more than 30 days, and deleted files stay in our storage provider’s recovery copy for up to 7 more days.",
      },
    ] satisfies PublicFact[],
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
