// The Settings list (Figma file A, Web pages 09): sections, rows and the
// route each row opens. `pane` is the key the frame highlights.
import {
  ChartNoAxesColumn,
  Bell,
  Cloud,
  CreditCard,
  Eye,
  FileDown,
  MapPin,
  MessageSquare,
  Newspaper,
  Package,
  Ruler,
  Shield,
  ShoppingBag,
  Sparkles,
  Store,
  Tag,
  User,
  Users,
  type IconComponent,
} from "@/components/icons";
import { CLOUD_PATH } from "@/lib/cloud";
import { SUPPORT_PATH } from "@/lib/support";
import { N_ } from "@/i18n/marker";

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
  | "cloud"
  | "wholesale"
  | "press-kit"
  | "inquiries"
  | "orders"
  | "appearance"
  | "help"
  | "body"
  | "designer"
  | "payout"
  | "shop"
  | "earnings";

export interface SettingsNavItem {
  pane: SettingsPane;
  title: string;
  subtitle?: string;
  href: string;
  icon: IconComponent;
}

export interface SettingsNavSection {
  title: string;
  items: SettingsNavItem[];
}

export const PARENT_APPROVAL_HREF = "/dashboard/settings/parent-approval";
export const SETTINGS_HOME = "/dashboard/settings";
export const SUPPORT_HREF = SUPPORT_PATH;
export const HELP_HREF = "/dashboard/settings/help";

/** The rows that need the deployment's press and buyer accounts (capability press_buyers). */
export const PRESS_BUYER_PANES: readonly SettingsPane[] = [
  "press",
  "buyer",
  "orders",
];

export const ACCOUNT_SECTION: SettingsNavSection = {
  title: N_("Account"),
  items: [
    {
      pane: "profile",
      title: N_("Edit Profile"),
      subtitle: N_("Name, bio and photo"),
      href: "/dashboard/settings/profile",
      icon: User,
    },
    {
      pane: "account",
      title: N_("Account and Data"),
      subtitle: N_("Download, connections and deletion"),
      href: "/dashboard/settings/account",
      icon: FileDown,
    },
    {
      pane: "notifications",
      title: N_("Notifications"),
      subtitle: N_("Push and email alerts"),
      href: "/dashboard/settings/notifications",
      icon: Bell,
    },
    {
      pane: "privacy",
      title: N_("Privacy and Consent"),
      subtitle: N_("Model training and consent history"),
      href: "/dashboard/settings/privacy",
      icon: Shield,
    },
    {
      pane: "sharing",
      title: N_("Measurement Sharing"),
      subtitle: N_("Designers who can see your measurements"),
      href: "/dashboard/settings/measurement-sharing",
      icon: Ruler,
    },
    {
      pane: "location",
      title: N_("Profile Location"),
      subtitle: N_("Country for prices and payouts, city for nearby designers"),
      href: "/dashboard/settings/location",
      icon: MapPin,
    },
    {
      pane: "roles",
      title: N_("Account Roles"),
      subtitle: N_("Organiser and model"),
      href: "/dashboard/settings/roles",
      icon: Users,
    },
    {
      pane: "press",
      title: N_("Press Account"),
      subtitle: N_("Accreditation, press kits and early replays"),
      href: "/dashboard/settings/press",
      icon: Newspaper,
    },
    {
      pane: "buyer",
      title: N_("Buyer Account"),
      subtitle: N_("Wholesale inquiries and line sheets"),
      href: "/dashboard/settings/buyer",
      icon: Store,
    },
    {
      pane: "cloud",
      title: N_("Apparule Cloud"),
      subtitle: N_("Ask for a hosted instance"),
      href: CLOUD_PATH,
      icon: Cloud,
    },
  ],
};

export const APPEARANCE_ITEM: SettingsNavItem = {
  pane: "appearance",
  title: N_("Appearance"),
  href: "/dashboard/settings/appearance",
  icon: Eye,
};

export const BODY_ITEM: SettingsNavItem = {
  pane: "body",
  title: N_("Body"),
  subtitle: N_("The body your 3D models show"),
  href: "/dashboard/settings/body",
  icon: User,
};

export const HEIGHT_ICON = Ruler;
export const HELP_ICON = MessageSquare;

export const DESIGNER_SECTION: SettingsNavSection = {
  title: N_("Designers"),
  items: [
    {
      pane: "designer",
      title: N_("Become a Designer"),
      subtitle: N_("Sell made to measure looks"),
      href: "/dashboard/settings/designer",
      icon: Sparkles,
    },
    {
      pane: "payout",
      title: N_("Payout Account"),
      subtitle: N_("Bank account for your earnings"),
      href: "/dashboard/settings/payout",
      icon: CreditCard,
    },
    {
      pane: "shop",
      title: N_("Cueprise Store"),
      subtitle: N_("Show your ready-made items"),
      href: "/dashboard/settings/shop",
      icon: ShoppingBag,
    },
    {
      pane: "earnings",
      title: N_("Earnings"),
      subtitle: N_("Balance, escrow and payouts"),
      href: "/dashboard/earnings",
      icon: ChartNoAxesColumn,
    },
    {
      pane: "wholesale",
      title: N_("Wholesale Settings"),
      subtitle: N_("What buyers see of your collection"),
      href: "/dashboard/settings/wholesale",
      icon: Tag,
    },
    {
      pane: "press-kit",
      title: N_("Press Kit"),
      subtitle: N_("Biography, images and contacts for journalists"),
      href: "/dashboard/settings/press-kit",
      icon: Newspaper,
    },
    {
      pane: "inquiries",
      title: N_("Wholesale Inquiries"),
      subtitle: N_("Your line sheet requests"),
      href: "/dashboard/settings/inquiries",
      icon: MessageSquare,
    },
    {
      pane: "orders",
      title: N_("Wholesale Orders"),
      subtitle: N_("Orders and sample requests from buyers"),
      href: "/dashboard/wholesale",
      icon: Package,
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
  if (pathname.startsWith(CLOUD_PATH)) return "cloud";
  if (pathname.startsWith("/dashboard/wholesale")) return "orders";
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
    "help",
    "body",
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
