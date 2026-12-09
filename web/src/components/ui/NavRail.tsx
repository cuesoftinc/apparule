// NavRail + NavRailItem — Figma "Web Rail" (1063:77788): the 72 px icon rail
// from 744 px (the one rail for tablet and desktop); below 744 the phone top
// bar and bottom bar take over (PhoneTabBar). With `hoverExpand` the rail
// rests at 72 and opens to 244 (icons and labels) as an overlay while the
// pointer is on it or keyboard focus is inside it — the 72 px slot never
// changes, so the content does not shift. As on Instagram, the logo sits at
// the top, the nav group is centred on the window (not between the logo and
// the footer), and the footer sits at the bottom; opening the rail moves no icon and not
// the mark (the lettering fades in beside it). Escape closes the panel and
// it stays closed until the pointer leaves the rail or keyboard focus moves.
// Touch never hovers: a tap on the mark pins the labelled panel open until a
// tap outside it or Escape. Items: Home · Discover · Reels · Messages · Notifications · Create · Orders
// · Vault · Profile; footer: Settings · Appearance (theme cycle) · Help and
// Support. State default / active / hover / pressed / focus.
"use client";

import clsx from "clsx";
import {
  useEffect,
  useRef,
  useState,
  type FocusEvent,
  type PointerEvent,
  type ReactNode,
} from "react";
import Link from "next/link";
import {
  Bell,
  CircleHelp,
  Compass,
  Home,
  Plus,
  Ruler,
  Send,
  Settings,
  ShoppingBag,
  SquarePlay,
  User,
  type LucideIcon,
} from "lucide-react";
import {
  THEME_CYCLE,
  THEME_ICONS,
  themeToggleLabel,
} from "@/components/ui/ThemeToggle";
import { useTheme } from "@/design/ThemeProvider";
import { BrandLetters, BrandMark } from "@/components/ui/BrandWordmark";
import { HomeFilled } from "@/components/icons/HomeFilled";
import { SUPPORT_PATH } from "@/lib/support";

export interface NavRailItemSpec {
  key: string;
  label: string;
  href: string;
  icon: LucideIcon;
  /** Orders badge (MI-16): unread count, clears on tab visit. */
  badge?: number;
  /** Unread dot (Messages, Notifications). */
  dot?: boolean;
  /**
   * Action items (Create opens its menu) render as a button firing this
   * with the pressed element instead of a Link — the href stays as the
   * fallback for decorative rails (marketing thumbs) that pass no handler.
   */
  onSelect?: (anchor: HTMLElement) => void;
}

export const DEFAULT_NAV_ITEMS: NavRailItemSpec[] = [
  { key: "home", label: "Home", href: "/dashboard", icon: Home },
  {
    key: "explore",
    label: "Discover",
    href: "/dashboard/explore",
    icon: Compass,
  },
  {
    key: "reels",
    label: "Reels",
    href: "/dashboard/reels",
    icon: SquarePlay,
  },
  {
    key: "messages",
    label: "Messages",
    href: "/dashboard/messages",
    icon: Send,
  },
  {
    key: "notifications",
    label: "Notifications",
    href: "/dashboard/notifications",
    icon: Bell,
  },
  { key: "create", label: "Create", href: "/dashboard/create", icon: Plus },
  {
    key: "orders",
    label: "Orders",
    href: "/dashboard/orders",
    icon: ShoppingBag,
  },
  { key: "vault", label: "Vault", href: "/dashboard/vault", icon: Ruler },
  { key: "profile", label: "Profile", href: "/dashboard/profile", icon: User },
];

const SETTINGS_ITEM: NavRailItemSpec = {
  key: "settings",
  label: "Settings",
  href: "/dashboard/settings",
  icon: Settings,
};

export interface NavRailProps {
  items?: NavRailItemSpec[];
  activeKey: string;
  /** Pinned open: 244 with labels, in flow (the gallery's expanded demo). */
  expanded?: boolean;
  /**
   * The app rail: a 72 px slot in flow; the 244 px panel opens over the
   * content while hovered or keyboard-focused and closes on leave.
   */
  hoverExpand?: boolean;
  /** Keeps a hover rail open while its Create menu is up. */
  hold?: boolean;
  supportHref?: string;
  /** Landmark label — instances on one page must be distinct (landmark
   * rules; 2026-07-21 audit: duplicate "Primary" landmarks). */
  ariaLabel?: string;
  className?: string;
}

/** Keyboard focus only: a tap or click on a control never opens the rail. */
function isKeyboardFocus(target: EventTarget): boolean {
  try {
    return (target as Element).matches(":focus-visible");
  } catch {
    return true;
  }
}

export function NavRail({
  items = DEFAULT_NAV_ITEMS,
  activeKey,
  expanded: pinned = false,
  hoverExpand = false,
  hold = false,
  supportHref = SUPPORT_PATH,
  ariaLabel = "Primary",
  className,
}: NavRailProps) {
  const { preference, setPreference } = useTheme();
  const [pointerInside, setPointerInside] = useState(false);
  const [focusInside, setFocusInside] = useState(false);
  // Escape holds the panel shut while the pointer stays where the open panel
  // was: closing slides the panel out from under a pointer on a label, and
  // the next move back to the icons would otherwise re-open it.
  const [dismissed, setDismissed] = useState(false);
  // A tap on the mark pins the panel open (touch cannot hover): it closes on
  // a press outside the rail or on Escape.
  const [tapOpen, setTapOpen] = useState(false);
  const panelBox = useRef<DOMRect | null>(null);
  const navRef = useRef<HTMLElement>(null);
  const expanded =
    pinned ||
    (hoverExpand && (pointerInside || focusInside || hold || tapOpen));
  // Escape dismisses the open panel (WCAG 1.4.13), hovered or focused.
  const open = hoverExpand && (pointerInside || focusInside || tapOpen);
  useEffect(() => {
    if (!open) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      panelBox.current = navRef.current?.getBoundingClientRect() ?? null;
      setPointerInside(false);
      setFocusInside(false);
      setTapOpen(false);
      setDismissed(true);
    };
    document.addEventListener("keydown", onKeyDown);
    return () => document.removeEventListener("keydown", onKeyDown);
  }, [open]);
  useEffect(() => {
    if (!tapOpen) return;
    const onPress = (event: globalThis.PointerEvent) => {
      if (!navRef.current?.contains(event.target as Node)) setTapOpen(false);
    };
    document.addEventListener("pointerdown", onPress);
    return () => document.removeEventListener("pointerdown", onPress);
  }, [tapOpen]);
  // A dismissed rail reopens only once the pointer leaves the open panel's box.
  useEffect(() => {
    if (!dismissed) return;
    const onMove = (event: globalThis.PointerEvent) => {
      const box = panelBox.current;
      if (
        !box ||
        event.clientX < box.left ||
        event.clientX > box.right ||
        event.clientY < box.top ||
        event.clientY > box.bottom
      ) {
        setDismissed(false);
      }
    };
    document.addEventListener("pointermove", onMove);
    return () => document.removeEventListener("pointermove", onMove);
  }, [dismissed]);
  // Touch never hovers: only a mouse or pen opens the rail. A move counts as
  // well as an enter: a rail drawn under a resting pointer gets no enter.
  const onPointerEnter = (event: PointerEvent) => {
    if (event.pointerType !== "touch" && !dismissed) setPointerInside(true);
  };
  const onFocus = (event: FocusEvent) => {
    if (!isKeyboardFocus(event.target)) return;
    setDismissed(false);
    setFocusInside(true);
  };
  const onBlur = (event: FocusEvent) => {
    if (!event.currentTarget.contains(event.relatedTarget as Node | null)) {
      setFocusInside(false);
    }
  };
  // Tri-state cycle (theme contract 2026-07-20): light → dark → system.
  const ThemeIcon = THEME_ICONS[preference];
  const rail = (
    <nav
      ref={navRef}
      data-expanded={expanded}
      data-hover-expand={hoverExpand || undefined}
      aria-label={ariaLabel}
      onPointerEnter={hoverExpand ? onPointerEnter : undefined}
      onPointerMove={hoverExpand ? onPointerEnter : undefined}
      onPointerLeave={hoverExpand ? () => setPointerInside(false) : undefined}
      onFocus={hoverExpand ? onFocus : undefined}
      onBlur={hoverExpand ? onBlur : undefined}
      className={clsx(
        // three rows: the nav group sits in the middle one, so it is centred
        // on the window whatever the head and the footer weigh
        "grid grid-rows-[minmax(auto,1fr)_auto_minmax(auto,1fr)] gap-1 border-r border-border bg-bg px-3 pb-4 pt-5",
        expanded ? "w-[244px]" : "w-[72px]",
        hoverExpand
          ? clsx(
              "absolute inset-y-0 left-0 z-40 overflow-x-clip transition-[width,box-shadow] duration-120 ease-standard motion-reduce:transition-none",
              expanded && "shadow-[8px_0_24px_rgba(0,0,0,0.08)]",
            )
          : "h-full",
        className,
      )}
    >
      {/* The mark keeps one box in both states; the lettering beside it
          fades in, so opening the rail never moves the logo. */}
      <div className="flex h-16 shrink-0 items-center self-start pb-6 pt-2 pl-2">
        <MarkTag
          interactive={hoverExpand}
          expanded={expanded}
          onToggle={() => {
            setDismissed(false);
            setTapOpen((value) => !value);
          }}
        >
          <BrandMark className="block size-8" />
          {hoverExpand || expanded ? (
            <BrandLetters
              className={clsx(
                "pointer-events-none absolute left-[35.56px] top-[-2.47px] block h-[36.25px] w-auto max-w-none",
                "transition-opacity duration-120 ease-standard motion-reduce:transition-none",
                expanded ? "opacity-100" : "opacity-0",
              )}
            />
          ) : null}
        </MarkTag>
      </div>
      <ul data-testid="rail-group" className="flex flex-col gap-1">
        {items.map((item) => (
          <li key={item.key}>
            <NavRailItem
              item={item}
              expanded={expanded}
              active={item.key === activeKey}
            />
          </li>
        ))}
      </ul>
      <ul
        data-testid="rail-footer"
        className="flex shrink-0 flex-col gap-1 self-end"
      >
        <li>
          <NavRailItem
            item={SETTINGS_ITEM}
            expanded={expanded}
            active={activeKey === "settings"}
          />
        </li>
        <li>
          <button
            type="button"
            onClick={() => setPreference(THEME_CYCLE[preference])}
            aria-label={themeToggleLabel(preference)}
            className={itemClasses(false, expanded)}
          >
            <span data-rail-icon className="shrink-0">
              <ThemeIcon size={24} />
            </span>
            {expanded ? (
              <span className="flex-1 truncate text-left">Appearance</span>
            ) : null}
          </button>
        </li>
        <li>
          <a
            href={supportHref}
            target="_blank"
            rel="noreferrer"
            aria-label="Help and Support"
            className={itemClasses(false, expanded)}
          >
            <span data-rail-icon className="shrink-0">
              <CircleHelp size={24} />
            </span>
            {expanded ? (
              <span className="flex-1 truncate">Help and Support</span>
            ) : null}
          </a>
        </li>
      </ul>
    </nav>
  );
  // The slot keeps 72 px in flow so the open panel overlays the content.
  return hoverExpand ? (
    <div data-testid="nav-rail-slot" className="relative h-full w-[72px]">
      {rail}
    </div>
  ) : (
    rail
  );
}

/** The mark: a button on a hover rail (a tap opens the labels), else a span. */
function MarkTag({
  interactive,
  expanded,
  onToggle,
  children,
}: {
  interactive: boolean;
  expanded: boolean;
  onToggle: () => void;
  children: ReactNode;
}) {
  if (!interactive) {
    return (
      <span data-testid="rail-mark" className="relative block size-8">
        {children}
      </span>
    );
  }
  return (
    <button
      type="button"
      data-testid="rail-mark"
      aria-label="Show labels"
      aria-expanded={expanded}
      onClick={(event) => {
        // a mouse already opens the panel by hover; touch, pen and keys tap
        if (
          (event.nativeEvent as globalThis.PointerEvent).pointerType !== "mouse"
        )
          onToggle();
      }}
      className="relative block size-8 cursor-pointer rounded-pill outline-offset-4 motion-reduce:transition-none"
    >
      {children}
    </button>
  );
}

// Figma "Web Rail Item" (1063:77610): 48px, fully rounded (C91: a circle at rest, a capsule open), gap 16, label 14px;
// active = accent tint + semibold ink; hover and pressed use the overlay
// tokens; focus ring 2px focus/ring.
function itemClasses(active: boolean, expanded: boolean): string {
  return clsx(
    "relative flex h-12 w-full items-center gap-4 rounded-pill px-3 text-body text-text",
    "cursor-pointer transition-colors duration-120 ease-standard motion-reduce:transition-none",
    "hover:bg-hover active:bg-pressed",
    active ? "bg-accent-tint font-semibold" : "font-normal",
    !expanded && "justify-center px-0",
  );
}

export function NavRailItem({
  item,
  active,
  expanded,
}: {
  item: NavRailItemSpec;
  active: boolean;
  expanded: boolean;
}) {
  const Icon = item.icon;
  const content = (
    <>
      <span data-rail-icon className="relative shrink-0">
        {active && item.key === "home" ? (
          <HomeFilled size={24} />
        ) : (
          <Icon size={24} />
        )}
        {item.badge ? (
          <span
            data-testid="nav-badge"
            className="tnum absolute -right-2 -top-1.5 grid min-w-4 place-items-center rounded-pill bg-like px-1 text-[10px] font-semibold leading-4 text-on-accent"
          >
            {item.badge}
          </span>
        ) : null}
        {item.dot && !expanded ? (
          <span
            data-testid="nav-dot"
            className="absolute -right-0.5 -top-0.5 size-2 rounded-pill bg-accent"
          />
        ) : null}
      </span>
      {expanded ? (
        <span className="flex-1 truncate text-left">{item.label}</span>
      ) : null}
      {item.dot && expanded ? (
        <span
          data-testid="nav-dot"
          aria-label="Unread"
          className="size-2 shrink-0 rounded-pill bg-accent"
        />
      ) : null}
    </>
  );
  if (item.onSelect) {
    // Action pillar (Create → its menu), not navigation.
    return (
      <button
        type="button"
        onClick={(event) => item.onSelect?.(event.currentTarget)}
        aria-haspopup="menu"
        aria-label={expanded ? undefined : item.label}
        data-state={active ? "active" : "default"}
        className={clsx("w-full", itemClasses(active, expanded))}
      >
        {content}
      </button>
    );
  }
  return (
    <Link
      href={item.href}
      // Rails also render inside decorative home-page thumbs, where
      // viewport prefetch 404s against unshipped /dashboard/* routes on
      // the live landing (W2.1 live-QA).
      prefetch={false}
      aria-current={active ? "page" : undefined}
      aria-label={expanded ? undefined : item.label}
      data-state={active ? "active" : "default"}
      className={itemClasses(active, expanded)}
    >
      {content}
    </Link>
  );
}
