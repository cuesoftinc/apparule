"use client";

// TabBar — design.md §8.2: active tab ×5 · Orders badge: none / count.
// Bottom tab bar Home · Explore · ➕ · Orders · Profile (design.md §3,
// pages.md Part C chrome — shared component naming web ⇄ Flutter).
// MI-16: the Orders badge increments with a springy scale pop and clears
// on tab visit (clearing is the page shell's job).
import Link from "next/link";
import clsx from "clsx";
import {
  Home,
  Package,
  Plus,
  Search,
  User,
  type LucideIcon,
} from "lucide-react";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export interface TabBarItemSpec {
  key: string;
  label: string;
  href: string;
  icon: LucideIcon;
}

// Figma master (49:384): explore uses the search glyph; create renders the
// 40px gradient FAB.
export const DEFAULT_TAB_ITEMS: TabBarItemSpec[] = [
  { key: "home", label: N_("Home"), href: "/dashboard", icon: Home },
  {
    key: "explore",
    label: N_("Explore"),
    href: "/dashboard/explore",
    icon: Search,
  },
  { key: "create", label: N_("Create"), href: "/dashboard/create", icon: Plus },
  {
    key: "orders",
    label: N_("Orders"),
    href: "/dashboard/orders",
    icon: Package,
  },
  {
    key: "profile",
    label: N_("Profile"),
    href: "/dashboard/profile",
    icon: User,
  },
];

export interface TabBarProps {
  items?: TabBarItemSpec[];
  activeKey: string;
  /** MI-16: unread Orders count — none / count. */
  ordersBadge?: number;
  /** Landmark label — instances on one page must be distinct (landmark
   * rules; 2026-07-21 audit: 4× "Tabs" landmarks on home). */
  ariaLabel?: string;
  className?: string;
}

export function TabBar({
  items = DEFAULT_TAB_ITEMS,
  activeKey,
  ordersBadge,
  ariaLabel = N_("Tabs"),
  className,
}: TabBarProps) {
  const t = useT();
  return (
    <nav
      aria-label={ariaLabel}
      className={clsx(
        "flex h-14 items-stretch border-t border-border bg-bg",
        className,
      )}
    >
      {items.map((item) => {
        const Icon = item.icon;
        const label = t(item.label);
        const active = item.key === activeKey;
        const badge = item.key === "orders" ? ordersBadge : undefined;
        return (
          <Link
            key={item.key}
            href={item.href}
            // Same rationale as NavRail: decorative home-page thumbs must
            // not viewport-prefetch /dashboard/* (W2.1 live-QA).
            prefetch={false}
            aria-label={label}
            aria-current={active ? "page" : undefined}
            data-state={active ? "active" : "default"}
            className={clsx(
              "relative flex flex-1 items-center justify-center",
              "transition-colors duration-120 ease-standard motion-reduce:transition-none",
              active ? "text-text" : "text-text-2 hover:text-text",
            )}
          >
            <span className="relative flex flex-col items-center gap-1">
              {item.key === "create" ? (
                // Figma master: 40px accent-gradient FAB with a white plus
                // and the pink glow shadow.
                <span className="grid size-10 place-items-center rounded-pill bg-accent-gradient text-on-accent shadow-[0_3px_8px_rgba(224,48,107,0.35)]">
                  <Icon size={20} strokeWidth={2.5} />
                </span>
              ) : (
                <Icon size={24} />
              )}
              {badge ? (
                <span
                  key={badge}
                  data-testid="tab-badge"
                  className={clsx(
                    "tnum absolute -top-2.5 start-1/2 ms-1 grid min-w-4 -translate-x-1/2 rtl:translate-x-1/2 place-items-center rounded-pill bg-like px-1 text-micro font-semibold leading-4 text-on-accent",
                    "animate-[pop-in_300ms_var(--ap-ease-standard)] motion-reduce:animate-none",
                  )}
                >
                  {badge}
                </span>
              ) : null}
              {active ? (
                <span
                  data-testid="active-dot"
                  className="absolute -bottom-[7px] size-1 rounded-pill bg-accent-gradient"
                />
              ) : null}
            </span>
          </Link>
        );
      })}
    </nav>
  );
}
