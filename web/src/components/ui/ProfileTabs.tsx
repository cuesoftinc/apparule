"use client";

// ProfileTabs — Figma "Profile Tabs" (527:4788): four icon tabs under the
// profile header, Looks · Reels · Reposts · Tagged. Each is a 48px target with
// hover, pressed and focus states; the selected one carries a 2px accent
// underline, 40px wide and centred. Roving tabindex with the arrow keys.
import { TabList } from "./TabList";
import {
  Play,
  Repeat2,
  Shirt,
  ShoppingBag,
  User,
  type IconComponent,
} from "@/components/icons";
import type { ProfileTab } from "@/models";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export const PROFILE_TABS: {
  key: ProfileTab;
  label: string;
  icon: IconComponent;
}[] = [
  { key: "looks", label: N_("Looks"), icon: Shirt },
  { key: "reels", label: N_("Reels"), icon: Play },
  { key: "reposts", label: N_("Reposts"), icon: Repeat2 },
  { key: "tagged", label: N_("Tagged"), icon: User },
  { key: "shop", label: N_("Shop"), icon: ShoppingBag },
];

export interface ProfileTabsProps {
  selected: ProfileTab;
  onSelect: (tab: ProfileTab) => void;
  /** The Shop tab shows once the designer has a Cueprise store connected. */
  showShop?: boolean;
  className?: string;
}

export function ProfileTabs({
  selected,
  onSelect,
  showShop = false,
  className,
}: ProfileTabsProps) {
  const t = useT();
  const tabs = PROFILE_TABS.filter((t) => t.key !== "shop" || showShop).map(
    (tab) => ({
      key: tab.key,
      label: <tab.icon size={24} aria-hidden />,
      ariaLabel: tab.label,
      id: `profile-tab-${tab.key}`,
      controls: "profile-panel",
      testId: tab.key,
    }),
  );
  return (
    <TabList
      tabs={tabs}
      value={selected}
      onChange={onSelect}
      label={t("Profile")}
      testId="profile-tabs"
      layout="fill"
      indicator="underline"
      size="lg"
      className={className}
    />
  );
}
