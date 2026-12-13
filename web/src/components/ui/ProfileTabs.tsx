"use client";

// ProfileTabs — Figma "Profile Tabs" (527:4788): four icon tabs under the
// profile header, Looks · Reels · Reposts · Tagged. Each is a 48px target with
// hover, pressed and focus states; the selected one carries a 2px accent
// underline, 40px wide and centred. Roving tabindex with the arrow keys.
import { Pressable } from "./Pressable";
import clsx from "clsx";
import {
  Play,
  Repeat2,
  Shirt,
  ShoppingBag,
  User,
  type IconComponent,
} from "@/components/icons";
import { useRef, type KeyboardEvent } from "react";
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
  const tabs = PROFILE_TABS.filter((t) => t.key !== "shop" || showShop);
  const refs = useRef<Record<string, HTMLButtonElement | null>>({});

  function onKeyDown(event: KeyboardEvent<HTMLButtonElement>, index: number) {
    const last = tabs.length - 1;
    const next =
      event.key === "ArrowRight"
        ? (index + 1) % tabs.length
        : event.key === "ArrowLeft"
          ? (index + last) % tabs.length
          : event.key === "Home"
            ? 0
            : event.key === "End"
              ? last
              : null;
    if (next === null) return;
    event.preventDefault();
    const tab = tabs[next];
    onSelect(tab.key);
    refs.current[tab.key]?.focus();
  }

  return (
    <div
      role="tablist"
      aria-label={t("Profile")}
      data-testid="profile-tabs"
      className={clsx(
        "flex h-12 items-stretch border-b border-border",
        className,
      )}
    >
      {tabs.map((tab, index) => {
        const active = tab.key === selected;
        const Icon = tab.icon;
        return (
          <Pressable
            key={tab.key}
            ref={(node) => {
              refs.current[tab.key] = node;
            }}
            role="tab"
            type="button"
            aria-selected={active}
            aria-label={tab.label}
            id={`profile-tab-${tab.key}`}
            aria-controls="profile-panel"
            data-tab={tab.key}
            tabIndex={active ? 0 : -1}
            onClick={() => onSelect(tab.key)}
            onKeyDown={(event) => onKeyDown(event, index)}
            className={clsx(
              "relative grid flex-1 place-items-center rounded-sm",
              "transition-colors duration-120 ease-standard motion-reduce:transition-none",
              "hover:bg-hover active:bg-pressed",
              active ? "text-text" : "text-text-2 hover:text-text",
            )}
          >
            <Icon size={24} aria-hidden />
            {active ? (
              <span
                data-testid="tab-indicator"
                aria-hidden
                className="absolute inset-x-0 bottom-0 h-0.5 bg-text"
              />
            ) : null}
          </Pressable>
        );
      })}
    </div>
  );
}
