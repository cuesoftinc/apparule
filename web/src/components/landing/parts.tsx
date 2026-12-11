import type { AnchorHTMLAttributes, ReactNode } from "react";
import clsx from "clsx";
import { CheckMark, Glyph, type GlyphName } from "./landing-glyphs";
import { CONTROL, EDGE, INK, MEASURE, STATE, ty } from "./landing-type";
import { Reveal } from "./motion/Reveal";

// The shared parts of the landing (spec C85 §1): Section, Container,
// SectionHeader and LandingButton, the icon holder and the display-only
// pills. The app's cards are in cards.tsx; devices in device/.

// Icons of the landing: the Figma Icon master's drawings (landing-glyphs.tsx).
// "bookmark" is the Save glyph, which is the hanger.
const ICONS = {
  user: "user",
  check: "check",
  search: "search",
  shirt: "shirt",
  bag: "bag",
  send: "send",
  pencil: "pencil",
  home: "home",
  hanger: "hanger",
  bookmark: "hanger",
  camera: "camera",
  card: "credit-card",
  mail: "mail",
  flag: "flag",
  block: "block",
  alert: "alert",
  settings: "settings",
  phone: "phone",
} as const satisfies Record<string, GlyphName>;
export type IconName = keyof typeof ICONS;

export function LandingIcon({
  name,
  className,
}: {
  name: IconName;
  className?: string;
}) {
  return <Glyph name={ICONS[name]} className={className} />;
}

/** A tinted round icon holder: 40 px beside features, 36 px on rules. */
export function IconWrap({
  name,
  size = 40,
}: {
  name: IconName;
  size?: 36 | 40;
}) {
  return (
    <span
      className={clsx(
        "grid shrink-0 place-items-center rounded-full bg-ln-accent-tint",
        size === 40 ? "size-10" : "size-9",
      )}
    >
      <LandingIcon name={name} />
    </span>
  );
}

/** Display-only pill (Badge): not a control. */
export function Pill({
  children,
  tone = "neutral",
  className,
}: {
  children: ReactNode;
  tone?: "neutral" | "fits";
  className?: string;
}) {
  return (
    <span
      data-display=""
      className={clsx(
        "inline-flex items-center justify-center gap-1.5 rounded-full px-3 py-1",
        tone === "fits"
          ? clsx(ty("label", INK.fits), "bg-ln-fits-tint")
          : clsx(ty("label"), "bg-ln-ground"),
        className,
      )}
    >
      {children}
    </span>
  );
}

export function FitsYou() {
  return (
    <Pill tone="fits">
      <CheckMark />
      Fits You
    </Pill>
  );
}

/**
 * Button of the landing (§1.3, §1.6, C91): Primary (accent fill), Secondary
 * (raised fill) and Ghost (accent text), 12 px corners, 48 tall on phones and
 * 52 from 744; size "nav" is the nav bar's 40 tall button. Hover and press
 * change colours only. A ghost button that starts a line takes `edge`: its
 * text sits on the column edge and its fill reaches out past it by the
 * padding (16 under 744, 20 from 744), as the geometry guard checks.
 */
export function LandingButton({
  href,
  variant = "primary",
  size = "page",
  edge = false,
  children,
  className,
  ...rest
}: Omit<AnchorHTMLAttributes<HTMLAnchorElement>, "href"> & {
  href: string;
  variant?: "primary" | "secondary" | "ghost";
  size?: "page" | "nav";
  /** The text on its column edge: true, or "stacked" where it starts a line only while its row stacks (under 1180). */
  edge?: boolean | "stacked";
}) {
  return (
    <a
      href={href}
      data-variant={variant}
      className={clsx(
        "inline-flex min-w-11 items-center justify-center gap-2 rounded-(--ln-radius-button)",
        size === "nav"
          ? "px-5"
          : variant === "ghost"
            ? "px-4 min-[744px]:px-5"
            : "px-5",
        edge === true && EDGE.button,
        edge === "stacked" && EDGE.buttonStacked,
        size === "nav"
          ? // the bar's row is drawn in px, so it fits the bar at any text size
            clsx("h-[40px]", ty("navButton"))
          : clsx("h-12 min-[744px]:h-[52px]", ty("button")),
        CONTROL,
        variant === "primary" && STATE.primary,
        variant === "secondary" && STATE.secondary,
        variant === "ghost" && clsx("text-ln-accent-pressed", STATE.ghost),
        className,
      )}
      {...rest}
    >
      {children}
    </a>
  );
}

/** Binds a line's last two words, so its last line never holds one word where text-pretty or text-balance still leaves one. */
export function unorphan(text: string): string {
  return text.replace(/\s+(\S+)\s*$/, "\u00a0$1");
}

/**
 * Section header (§1.2): the eyebrow, the title and the lead as one block,
 * which reveals first in its section. Pattern "centred" (A) sits over
 * full-width content with the lead at most 760 wide; pattern "column" (B) is
 * the left-aligned copy beside a device or film, the lead at most 640. The
 * lead is balanced and its last two words are bound, so it never leaves one word alone on its last line.
 */
export function SectionHeader({
  eyebrow,
  title,
  subtitle,
  pattern = "column",
  titleId,
  headingLevel: Heading = "h2",
  className,
}: {
  eyebrow?: string;
  title: string;
  subtitle?: string;
  pattern?: "centred" | "column";
  titleId?: string;
  headingLevel?: "h1" | "h2";
  className?: string;
}) {
  const centred = pattern === "centred";
  return (
    <Reveal
      as="header"
      data-header={pattern}
      className={clsx(
        "flex flex-col",
        centred ? "items-center text-center" : "items-start",
        className,
      )}
    >
      {eyebrow ? (
        <p className={clsx(ty("eyebrow"), "mb-(--ln-eyebrow-gap)")}>
          {eyebrow}
        </p>
      ) : null}
      <Heading id={titleId} className={ty("section")}>
        {title}
      </Heading>
      {subtitle ? (
        <p
          className={clsx(
            ty("lead"),
            "mt-(--ln-title-gap) text-balance!",
            centred ? MEASURE.centred : MEASURE.lead,
          )}
        >
          {unorphan(subtitle)}
        </p>
      ) : null}
    </Reveal>
  );
}

/**
 * A feature (§1.3, P6 Block B and C): the tinted 40 px icon, 16, the title
 * in the item role, 8, the body. No box: it sits on the section ground in
 * its columns. Display only.
 */
export function Feature({
  icon,
  title,
  body,
  as: Tag = "div",
  className,
}: {
  icon: IconName;
  title: string;
  body: string;
  as?: "div" | "article";
  className?: string;
}) {
  return (
    <Tag
      data-display=""
      data-feature=""
      className={clsx("flex min-w-0 flex-col items-start", className)}
    >
      <IconWrap name={icon} />
      <h3 className={clsx(ty("item"), "mt-4 w-full")}>{title}</h3>
      <p className={clsx(ty("body"), MEASURE.body, "mt-2 w-full")}>{body}</p>
    </Tag>
  );
}

/**
 * Content column of every section (§1.1): at most 1200 wide, on the band's
 * side margin (16 under 744, 40 from 744), so at 1440 it runs from 120 to
 * 1320. Lay blocks on its columns with `.ln-grid` (4, 8 or 12 columns).
 */
export function Container({
  children,
  className,
}: {
  children: ReactNode;
  className?: string;
}) {
  return (
    <div
      data-container=""
      className={clsx(
        "mx-auto w-full max-w-[calc(1200px+2*var(--ln-margin))] px-(--ln-margin)",
        className,
      )}
    >
      {children}
    </div>
  );
}

/**
 * A page section (§1.2, §1.4): on the page ground (or, with `tint`, the
 * full-bleed accent-tint band of the two endings), the band's section padding
 * (160, 120 or 88 top and bottom; `padding={false}` for a section that sets
 * its own), a nav-clear anchor, and its Container.
 */
export function Section({
  id,
  tint = false,
  tone = "ground",
  padding = true,
  labelledBy,
  children,
  className,
}: {
  id?: string;
  tint?: boolean;
  /** The public pages' alternating grounds; the landing keeps "ground". */
  tone?: "ground" | "surface";
  padding?: boolean;
  labelledBy?: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <section
      id={id}
      aria-labelledby={labelledBy}
      data-section=""
      data-band={tint ? "tint" : undefined}
      className={clsx(
        "scroll-mt-(--landing-nav-h)",
        padding && "py-(--ln-section-y)",
        tint
          ? "bg-ln-accent-tint"
          : tone === "surface"
            ? "bg-ln-surface"
            : "bg-ln-ground",
        className,
      )}
    >
      <Container>{children}</Container>
    </section>
  );
}
