"use client";

// Phone chrome (< 744 px): the floating glass tab bar (Home · Discover ·
// Measure · Reels · You) and the Home header (create plus, wordmark centred,
// notifications heart and messages). C61: the bar floats over content that stays visible around it, with
// no fade, scrim or fill below; the content column carries a bottom inset.
// The bar is the app's 358 px pill, centred: it never stretches with the window.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import Link from "next/link";
import {
  Compass,
  Heart,
  Home,
  Plus,
  Ruler,
  Send,
  SquarePlay,
  type LucideIcon,
} from "lucide-react";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { Avatar } from "@/components/ui/Avatar";
import { HomeFilled } from "@/components/icons/HomeFilled";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

interface PhoneTab {
  key: string;
  label: string;
  href: string;
  icon: LucideIcon | null;
}

const TABS: PhoneTab[] = [
  { key: "home", label: N_("Home"), href: "/dashboard", icon: Home },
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
  { key: "profile", label: N_("You"), href: "/dashboard/profile", icon: null },
];

export function PhoneTabBar({
  activeKey,
  hiddenKeys = [],
  profileHref,
  avatarUrl,
  name,
}: {
  activeKey: string;
  /** Tabs this deployment does not offer (Reels where it runs no transcoder). */
  hiddenKeys?: string[];
  profileHref: string;
  avatarUrl: string | null;
  name: string;
}) {
  const t = useT();
  return (
    <nav
      aria-label={t("Tabs")}
      className="fixed bottom-3 start-1/2 z-20 flex h-16 w-[358px] max-w-[calc(100%-2rem)] -translate-x-1/2 rtl:translate-x-1/2 items-center justify-between rounded-pill border border-border bg-bg/80 px-2 shadow-[0_4px_20px_rgba(14,18,32,0.14)] backdrop-blur-xl md:hidden"
    >
      {TABS.filter((tab) => !hiddenKeys.includes(tab.key)).map((tab) => {
        const active = tab.key === activeKey;
        const Icon = tab.icon;
        return (
          <Link
            key={tab.key}
            href={tab.key === "profile" ? profileHref : tab.href}
            prefetch={false}
            aria-label={t(tab.label)}
            aria-current={active ? "page" : undefined}
            data-state={active ? "active" : "default"}
            className={clsx(
              "relative grid h-12 w-[72px] min-w-0 shrink place-items-center rounded-pill text-text",
              "cursor-pointer transition-colors duration-120 ease-standard motion-reduce:transition-none",
              "hover:bg-hover active:bg-pressed",
              active && "bg-accent-tint",
            )}
          >
            {Icon ? (
              active && tab.key === "home" ? (
                <HomeFilled size={24} />
              ) : (
                <Icon size={24} />
              )
            ) : (
              <Avatar size={32} name={name} src={avatarUrl} />
            )}
          </Link>
        );
      })}
    </nav>
  );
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
  const side =
    "relative grid size-11 cursor-pointer place-items-center rounded-pill text-text hover:bg-hover active:bg-pressed";
  return (
    <header className="grid h-14 grid-cols-[88px_1fr_88px] items-center px-2 md:hidden">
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
