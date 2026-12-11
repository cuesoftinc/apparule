"use client";

// Phone chrome (< 744 px): the tab items of the floating glass bar (Home ·
// Discover · Measure · Reels · You; the bar itself is ui/TabBar) and the Home
// header (create plus, wordmark centred, notifications heart and messages),
// which slides away on scroll down and returns on scroll up.
import { Pressable } from "@/components/ui/Pressable";
import { useHideOnScroll } from "@/components/ui/useHideOnScroll";
import type { TabBarItemSpec } from "@/components/ui/TabBar";
import Link from "next/link";
import {
  Compass,
  Heart,
  Home,
  Plus,
  Ruler,
  Send,
  SquarePlay,
} from "@/components/icons";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { Avatar } from "@/components/ui/Avatar";
import { HomeFilled } from "@/components/icons/HomeFilled";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

/** The phone's tabs; Reels is left out where the deployment runs no transcoder. */
export function phoneTabItems({
  reels,
  profileHref,
  avatarUrl,
  name,
}: {
  reels: boolean;
  profileHref: string;
  avatarUrl: string | null;
  name: string;
}): TabBarItemSpec[] {
  const items: TabBarItemSpec[] = [
    {
      key: "home",
      label: N_("Home"),
      href: "/dashboard",
      icon: Home,
      activeIcon: HomeFilled,
    },
    {
      key: "explore",
      label: N_("Discover"),
      href: "/dashboard/explore",
      icon: Compass,
    },
    {
      key: "measure",
      label: N_("Measure"),
      href: "/dashboard/measure",
      icon: Ruler,
    },
    {
      key: "reels",
      label: N_("Reels"),
      href: "/dashboard/reels",
      icon: SquarePlay,
    },
    {
      key: "profile",
      label: N_("You"),
      href: profileHref,
      render: () => <Avatar size={32} name={name} src={avatarUrl} />,
    },
  ];
  return items.filter((item) => reels || item.key !== "reels");
}

/** Home header (R16): create plus left, wordmark centred, heart and messages right. */
export function PhoneHomeHeader({
  onCreate,
  unread,
  messagesUnread = false,
}: {
  onCreate: (anchor: HTMLElement) => void;
  unread: boolean;
  messagesUnread?: boolean;
}) {
  const t = useT();
  const { barProps } = useHideOnScroll();
  const side =
    "relative grid size-11 cursor-pointer place-items-center rounded-pill text-text hover:bg-hover active:bg-pressed";
  return (
    <header
      {...barProps}
      className="ap-glass-top sticky top-0 z-10 grid h-top-bar grid-cols-[88px_1fr_88px] items-center px-3 md:hidden"
    >
      <div className="flex">
        <Pressable
          type="button"
          aria-label={t("Create")}
          aria-haspopup="menu"
          onClick={(event) => onCreate(event.currentTarget)}
          className={side}
        >
          <Plus size={24} />
        </Pressable>
      </div>
      <BrandWordmark className="mx-auto block h-6 w-auto" />
      <div className="flex justify-end">
        <Link
          href="/dashboard/notifications"
          prefetch={false}
          aria-label={t("Notifications")}
          className={side}
        >
          <Heart size={24} />
          {unread ? (
            <span
              data-testid="bell-dot"
              className="absolute end-2.5 top-2.5 size-2 rounded-pill bg-accent"
            />
          ) : null}
        </Link>
        <Link
          href="/dashboard/messages"
          prefetch={false}
          aria-label={t("Messages")}
          className={side}
        >
          <Send size={24} />
          {messagesUnread ? (
            <span
              data-testid="nav-dot"
              className="absolute end-2.5 top-2.5 size-2 rounded-pill bg-accent"
            />
          ) : null}
        </Link>
      </div>
    </header>
  );
}
