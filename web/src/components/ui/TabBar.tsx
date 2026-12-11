"use client";

// TabBar — the one tab bar: a floating glass pill (FloatingBar) of tabs, as
// the app draws it, with the active tab on an accent tint · Orders badge:
// none / count (MI-16: it increments with a springy scale pop and clears on
// tab visit, the page shell's job). `dock` rests it fixed at the screen's
// foot, keyboard aware, and publishes the room it takes (FloatingBarDock);
// without it the bar sits in the flow.
import Link from "next/link";
import clsx from "clsx";
import {
  Home,
  Package,
  Plus,
  Search,
  User,
  type IconComponent,
} from "@/components/icons";
import type { ComponentType, ReactNode } from "react";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { FloatingBar, FloatingBarDock } from "./FloatingBar";

type TabIcon = ComponentType<{ size?: number; strokeWidth?: number }>;

export interface TabBarItemSpec {
  key: string;
  label: string;
  href: string;
  icon?: IconComponent | TabIcon;
  /** The glyph while this tab is active (a filled house). */
  activeIcon?: TabIcon;
  /** A glyph of its own (the avatar), in place of the icon. */
  render?: () => ReactNode;
  /** `fab`: the accent-gradient create button. */
  emphasis?: "fab";
}

// Explore uses the search glyph; create renders the gradient FAB.
export const DEFAULT_TAB_ITEMS: TabBarItemSpec[] = [
  { key: "home", label: N_("Home"), href: "/dashboard", icon: Home },
  {
    key: "explore",
    label: N_("Explore"),
    href: "/dashboard/explore",
    icon: Search,
  },
  {
    key: "create",
    label: N_("Create"),
    href: "/dashboard/create",
    icon: Plus,
    emphasis: "fab",
  },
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
  /** Rest fixed at the screen's foot (the dock takes `className`). */
  dock?: boolean;
  className?: string;
}

export function TabBar({
  items = DEFAULT_TAB_ITEMS,
  activeKey,
  ordersBadge,
  ariaLabel = N_("Tabs"),
  dock = false,
  className,
}: TabBarProps) {
  const t = useT();
  const bar = (
    <FloatingBar
      as="nav"
      aria-label={t(ariaLabel)}
      className={clsx(
        "flex h-(--ap-layout-bar-height) items-center justify-between p-(--ap-layout-bar-inset)",
        !dock && className,
      )}
    >
      {items.map((item) => {
        const Icon =
          item.key === activeKey && item.activeIcon
            ? item.activeIcon
            : item.icon;
        const label = t(item.label);
        const active = item.key === activeKey;
        const badge = item.key === "orders" ? ordersBadge : undefined;
        return (
          <Link
            key={item.key}
            href={item.href}
            // Decorative home-page thumbs must not viewport-prefetch
            // /dashboard/* (W2.1 live-QA).
            prefetch={false}
            aria-label={label}
            aria-current={active ? "page" : undefined}
            data-state={active ? "active" : "default"}
            className={clsx(
              "relative grid h-(--ap-layout-touch-target) w-(--ap-layout-bar-item-width) min-w-0 shrink place-items-center rounded-pill text-text",
              "transition-colors duration-120 ease-standard motion-reduce:transition-none",
              "hover:bg-hover active:bg-pressed",
              active && "bg-accent-tint",
            )}
          >
            <span className="relative grid place-items-center">
              {item.render ? (
                item.render()
              ) : item.emphasis === "fab" && Icon ? (
                <span className="grid size-10 place-items-center rounded-pill bg-accent-gradient text-on-accent">
                  <Icon size={20} strokeWidth={2.5} />
                </span>
              ) : Icon ? (
                <Icon size={24} />
              ) : null}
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
            </span>
          </Link>
        );
      })}
    </FloatingBar>
  );
  return dock ? (
    <FloatingBarDock placement="fixed" className={className}>
      {bar}
    </FloatingBarDock>
  ) : (
    bar
  );
}
