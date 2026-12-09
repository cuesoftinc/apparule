// The Settings list (Figma file A, Web pages 09): sections, rows and the
// route each row opens. `pane` is the key the frame highlights.
import {
  BarChart3,
  Bell,
  CreditCard,
  Eye,
  Lock,
  MapPin,
  MessageSquare,
  Newspaper,
  Ruler,
  ShoppingBag,
  Sparkles,
  Store,
  Tag,
  User,
  Users,
  type LucideIcon,
} from "lucide-react";
import { SUPPORT_PATH } from "@/lib/support";

export type SettingsPane =
  | "profile"
  | "account"
  | "parent"
  | "notifications"
  | "privacy"
  | "sharing"
  | "location"
  | "roles"
  | "press"
  | "buyer"
  | "wholesale"
  | "press-kit"
  | "inquiries"
  | "appearance"
  | "designer"
  | "payout"
  | "shop"
  | "earnings";

export interface SettingsNavItem {
  pane: SettingsPane;
  title: string;
  subtitle?: string;
  href: string;
  icon: LucideIcon;
}

export interface SettingsNavSection {
  title: string;
  items: SettingsNavItem[];
}

export const PARENT_APPROVAL_HREF = "/dashboard/settings/parent-approval";
export const SETTINGS_HOME = "/dashboard/settings";
export const SUPPORT_HREF = SUPPORT_PATH;

export const ACCOUNT_SECTION: SettingsNavSection = {
  title: "Account",
  items: [
    {
      pane: "profile",
      title: "Edit Profile",
      subtitle: "Name, bio and photo",
      href: "/dashboard/settings/profile",
      icon: User,
    },
    {
      pane: "account",
      title: "Account and Data",
      subtitle: "Download, connections and deletion",
      href: "/dashboard/settings/account",
      icon: Lock,
    },
    {
      pane: "notifications",
      title: "Notifications",
      subtitle: "Push and email alerts",
      href: "/dashboard/settings/notifications",
      icon: Bell,
    },
    {
      pane: "privacy",
      title: "Privacy and Consent",
      subtitle: "Model training and consent history",
      href: "/dashboard/settings/privacy",
      icon: Lock,
    },
    {
      pane: "sharing",
      title: "Measurement Sharing",
      subtitle: "Designers who can see your measurements",
      href: "/dashboard/settings/measurement-sharing",
      icon: Ruler,
    },
    {
      pane: "location",
      title: "Profile Location",
      subtitle: "Used to recommend nearby designers",
      href: "/dashboard/settings/location",
      icon: MapPin,
    },
    {
      pane: "roles",
      title: "Account Roles",
      subtitle: "Organiser and model",
      href: "/dashboard/settings/roles",
      icon: Users,
    },
    {
      pane: "press",
      title: "Press Account",
      subtitle: "Accreditation, press kits and early replays",
      href: "/dashboard/settings/press",
      icon: Newspaper,
    },
    {
      pane: "buyer",
      title: "Buyer Account",
      subtitle: "Wholesale inquiries and line sheets",
      href: "/dashboard/settings/buyer",
      icon: Store,
    },
  ],
};

export const APPEARANCE_ITEM: SettingsNavItem = {
  pane: "appearance",
  title: "Appearance",
  href: "/dashboard/settings/appearance",
  icon: Eye,
};

export const HEIGHT_ICON = Ruler;
export const HELP_ICON = MessageSquare;

export const DESIGNER_SECTION: SettingsNavSection = {
  title: "Designers",
  items: [
    {
      pane: "designer",
      title: "Become a Designer",
      subtitle: "Sell made to measure looks",
      href: "/dashboard/settings/designer",
      icon: Sparkles,
    },
    {
      pane: "payout",
      title: "Payout Account",
      subtitle: "Bank account for your earnings",
      href: "/dashboard/settings/payout",
      icon: CreditCard,
    },
    {
      pane: "shop",
      title: "Cueprise Store",
      subtitle: "Show your ready-made items",
      href: "/dashboard/settings/shop",
      icon: ShoppingBag,
    },
    {
      pane: "earnings",
      title: "Earnings",
      subtitle: "Balance, escrow and payouts",
      href: "/dashboard/earnings",
      icon: BarChart3,
    },
    {
      pane: "wholesale",
      title: "Wholesale Settings",
      subtitle: "What buyers see of your collection",
      href: "/dashboard/settings/wholesale",
      icon: Tag,
    },
    {
      pane: "press-kit",
      title: "Press Kit",
      subtitle: "Biography, images and contacts for journalists",
      href: "/dashboard/settings/press-kit",
      icon: Newspaper,
    },
    {
      pane: "inquiries",
      title: "Wholesale Inquiries",
      subtitle: "Your line sheet requests",
      href: "/dashboard/settings/inquiries",
      icon: MessageSquare,
    },
  ],
};

/**
 * Which pane a pathname shows; the index shows Account and Data. Designer
 * onboarding shows Payout Account to a designer and Become a Designer to
 * everyone else, so the list marks the row of the pane on screen.
 */
export function paneForPath(pathname: string, designer = false): SettingsPane {
  if (pathname.startsWith("/dashboard/earnings")) return "earnings";
  if (pathname.startsWith("/dashboard/designer/onboarding")) {
    return designer ? "payout" : "designer";
  }
  const rest = pathname.replace(/^\/dashboard\/settings\/?/, "").split("/")[0];
  if (rest === "parent-approval") return "parent";
  if (rest === "measurement-sharing") return "sharing";
  const known: SettingsPane[] = [
    "profile",
    "account",
    "notifications",
    "privacy",
    "location",
    "roles",
    "press",
    "buyer",
    "wholesale",
    "press-kit",
    "inquiries",
    "appearance",
    "designer",
    "payout",
    "shop",
  ];
  return (known as string[]).includes(rest)
    ? (rest as SettingsPane)
    : "account";
}

export function isSettingsIndex(pathname: string): boolean {
  return /^\/dashboard\/settings\/?$/.test(pathname);
}
