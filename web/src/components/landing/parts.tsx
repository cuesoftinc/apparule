// ui-standard: px-locked (the landing frame is drawn in px, so its spacing and radii stay px)
import type { AnchorHTMLAttributes, ReactNode } from "react";
import clsx from "clsx";
import { N_, tNow } from "@/i18n/marker";
import { CheckMark, Glyph, type GlyphName } from "./landing-glyphs";
import { LandingImage } from "./LandingImage";
import { Objects, type Placement } from "./Objects";
import { CONTROL, EDGE, INK, MEASURE, STATE, ty } from "./landing-type";
import { Counter } from "./motion/Counter";
import { Parallax } from "./motion/Parallax";
import { Reveal } from "./motion/Reveal";
import { SplitWords } from "./motion/SplitWords";
import type {
  DesignerContent,
  FeedPostContent,
  LookContent,
} from "./landing-content";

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

/** A tinted round icon holder: 40 px on feature cards, 36 px on rules. */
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
      data-pop=""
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
      {N_("Fits You")}
    </Pill>
  );
}

/**
 * Round button of the landing: Primary (accent fill), Secondary (raised) and
 * Ghost (accent text); Link is a quiet text with a trailing arrow, as Apple's
 * second call to action. Size "nav" is the nav bar's 40 tall button. A ghost
 * button that starts a line takes `edge`: its text sits on the column edge and
 * its fill reaches out past it by the padding.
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
  variant?: "primary" | "secondary" | "ghost" | "link";
  size?: "page" | "nav";
  /** The text on its column edge: true, or "stacked" where it starts a line only while its row stacks (under 1180). */
  edge?: boolean | "stacked";
}) {
  return (
    <a
      href={href}
      data-variant={variant}
      className={
        variant === "link"
          ? clsx(
              "group inline-flex min-h-11 items-center gap-1 rounded-md hover:underline hover:underline-offset-4",
              ty("lead", INK.accent),
              CONTROL,
              className,
            )
          : clsx(
              "inline-flex min-w-11 items-center justify-center gap-2 rounded-(--ln-radius-button) px-5",
              size === "nav" ? "h-[40px] pointer-coarse:h-11" : "h-[52px]",
              ty("button"),
              "active:scale-[0.98] motion-reduce:active:scale-100",
              CONTROL,
              edge === true && EDGE.button,
              edge === "stacked" && EDGE.buttonStacked,
              variant === "primary" && STATE.primary,
              variant === "secondary" && STATE.secondary,
              variant === "ghost" &&
                clsx("text-ln-accent-pressed", STATE.ghost),
              className,
            )
      }
      {...rest}
    >
      {children}
      {variant === "link" ? (
        <Glyph
          name="chevron-right"
          size={20}
          ink="text-ln-accent-pressed"
          className="transition-transform duration-200 group-hover:translate-x-0.5 motion-reduce:transition-none"
        />
      ) : null}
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
  center = false,
  pattern,
  titleId,
  headingLevel: Heading = "h2",
  prose = false,
  className,
}: {
  eyebrow?: string;
  title: string;
  subtitle?: string;
  center?: boolean;
  /** "centred" is `center`: the header over full-width content. */
  pattern?: "centred" | "column";
  titleId?: string;
  headingLevel?: "h1" | "h2";
  /** The public pages' wrap: the title and subtitle never end on a lone word. */
  prose?: boolean;
  className?: string;
}) {
  const centred = center || pattern === "centred";
  return (
    <Reveal
      from="group"
      data-header={centred ? "centred" : "column"}
      className={clsx(
        "flex flex-col gap-4",
        centred ? "items-center text-center" : "items-start",
        className,
      )}
    >
      {eyebrow ? <p className={ty("eyebrow")}>{eyebrow}</p> : null}
      <Heading
        id={titleId}
        data-words=""
        className={clsx(ty("section"), prose && "text-balance")}
      >
        <SplitWords text={title} />
      </Heading>
      {subtitle ? (
        <p
          className={clsx(
            ty("lead"),
            centred ? MEASURE.centred : "max-w-[900px]",
            prose && "text-pretty",
          )}
        >
          {unorphan(subtitle)}
        </p>
      ) : null}
    </Reveal>
  );
}

// ---- Cards -----------------------------------------------------------------

const CARD =
  "overflow-hidden rounded-(--ap-radius-xl) border border-(color:--ln-card-edge) bg-ln-surface shadow-(--ln-card-shadow)";

/**
 * Story Ring, Unseen, size S (Figma Story Ring 276:892): a 44 px target, a
 * separate 2 px solid ring 32 px across, a 2 px clear gap, then the 24 px
 * photo with its 1 px hairline.
 */
function StoryRing({
  picture,
  name,
}: {
  picture: DesignerContent["picture"];
  name: string;
}) {
  return (
    <span
      data-story-ring="unseen"
      className="grid size-8 shrink-0 place-items-center rounded-full border-2 border-solid border-ln-accent"
    >
      <span className="size-6 overflow-hidden rounded-full border border-ln-line">
        <LandingImage
          picture={picture}
          alt={tNow("Photo of {name}", { name })}
          sizes="24px"
          className="size-full object-cover"
          position="50% 30%"
        />
      </span>
    </span>
  );
}

// Media Action, Inline (Figma 465:5080): 44 px target, 10 px padding, a 24 px
// glyph, a 4 px gap, the count in Count (Space Grotesk 500, 14/20, tabular).
// Display only: no hover, pressed, pointer or focus.
function Action({ glyph, count }: { glyph: GlyphName; count?: string }) {
  return (
    <span className="inline-flex min-h-11 min-w-11 items-center justify-center gap-1 rounded-full p-2.5">
      <Glyph name={glyph} />
      {count ? <Counter text={count} className={ty("count")} /> : null}
    </span>
  );
}

/** A feed post of the app, shown as a sample: display only, nothing to tap. */
export function FeedPost({
  post,
  eager = false,
  sizes,
  className,
  peek = false,
  span = false,
}: {
  post: FeedPostContent;
  eager?: boolean;
  sizes: string;
  className?: string;
  /** Header and picture only, as the hero shows the post: the picture takes the height the card is given. */
  peek?: boolean;
  /** Spans more than one grid row (checked by the grid test). */
  span?: boolean;
}) {
  return (
    <article
      data-span={span || undefined}
      aria-label={tNow("Sample post by {designer}", {
        designer: post.designer,
      })}
      className={clsx(
        "flex min-w-0 flex-col overflow-hidden rounded-(--ap-radius-xl) bg-ln-surface shadow-(--ln-card-shadow)",
        !peek && "border border-(color:--ln-card-edge)",
        className,
      )}
    >
      <header className="flex items-center gap-2 py-0.5 pe-1 ps-3">
        <span className="grid size-11 shrink-0 place-items-center">
          <StoryRing picture="designer-red-gele" name={post.designer} />
        </span>
        <span className="flex min-w-0 flex-1 flex-col">
          <span className={clsx(ty("name"), "truncate")}>{post.designer}</span>
          <span
            className={clsx(ty("caption"), peek ? "line-clamp-2" : "truncate")}
          >
            {post.place}
          </span>
        </span>
        <span
          aria-hidden="true"
          className={clsx(
            "grid min-h-11 min-w-11 place-items-center",
            peek && "max-[1023px]:hidden",
          )}
        >
          <Glyph name="menu" />
        </span>
      </header>
      <div
        className={clsx(
          "w-full overflow-hidden",
          peek
            ? "relative min-h-40 flex-1 min-[744px]:min-h-48"
            : "aspect-[393/491.25]",
        )}
      >
        <LandingImage
          picture={post.picture}
          alt={post.alt}
          sizes={sizes}
          eager={eager}
          className={clsx("size-full object-cover", peek && "absolute inset-0")}
          position={post.position}
        />
      </div>
      {peek ? null : <PostFooter post={post} />}
    </article>
  );
}

function PostFooter({ post }: { post: FeedPostContent }) {
  return (
    <>
      <div aria-hidden="true" className="flex items-center px-1.5">
        <Action glyph="heart" count={post.likes} />
        <Action glyph="comment" count={post.comments} />
        <Action glyph="repost" count={post.reposts} />
        <Action glyph="share" count={post.shares} />
        <span className="flex-1" />
        <Action glyph="hanger" />
      </div>
      <div className="flex items-center gap-2 px-4 pt-1 pb-2">
        <Counter text={post.price} className={ty("price")} />
        <span className={clsx(ty("caption"), "whitespace-nowrap")}>
          {post.aboutPrice}
        </span>
        <FitsYou />
      </div>
      <p className={clsx(ty("bodyPrimary"), "px-4")}>{post.caption}</p>
      {post.commentsLink ? (
        <p className={clsx(ty("caption"), "flex min-h-11 items-center px-4")}>
          {post.commentsLink}
        </p>
      ) : null}
      {post.age ? (
        <p className={clsx(ty("caption"), "px-4 pb-4")}>{post.age}</p>
      ) : null}
    </>
  );
}

/** The text block under a card photo: one height on every card type, so photos side by side are equally tall. */
const CARD_BODY = "flex min-h-[8.5rem] flex-col items-start gap-1 p-3";

/** The photo of a look or designer card: at least `minHeight`, and it takes whatever height the card has beyond its text, so the text always sits at the bottom. */
function CardPhoto({
  minHeight,
  children,
}: {
  minHeight: number;
  children: ReactNode;
}) {
  return (
    <div data-photo="" className="relative w-full flex-1" style={{ minHeight }}>
      {children}
    </div>
  );
}

/** A look card: picture, name, designer and city, price, the Fits You badge. */
export function LookCard({
  look,
  sponsored = false,
  imageHeight = 124,
  sizes,
}: {
  look: LookContent;
  sponsored?: boolean;
  imageHeight?: number;
  sizes: string;
}) {
  return (
    <article className={clsx(CARD, "flex h-full min-w-0 flex-col")}>
      <CardPhoto minHeight={imageHeight}>
        <LandingImage
          picture={look.picture}
          alt={look.alt}
          sizes={sizes}
          className="absolute inset-0 size-full object-cover"
          position={look.position}
        />
        {sponsored ? (
          <Pill className="absolute bottom-1.5 start-2 px-2 py-[3px]">
            {N_("Sponsored")}
          </Pill>
        ) : null}
      </CardPhoto>
      <div className={CARD_BODY}>
        <h3 className={clsx(ty("bodyStrong"), "w-full truncate")}>
          {look.name}
        </h3>
        <p className={clsx(ty("caption"), "line-clamp-2 w-full")}>
          {look.designer} &middot; {look.city}
        </p>
        <Counter as="p" text={look.price} className={ty("money")} />
        <FitsYou />
      </div>
    </article>
  );
}

/** A designer card (Figma Designer Card): picture, name over city and speciality, followers, a Follow pill (display only). */
export function DesignerCard({
  designer,
  imageHeight = 124,
  sizes,
}: {
  designer: DesignerContent;
  imageHeight?: number;
  sizes: string;
}) {
  return (
    <article className={clsx(CARD, "flex h-full min-w-0 flex-col")}>
      <CardPhoto minHeight={imageHeight}>
        <LandingImage
          picture={designer.picture}
          alt={designer.alt}
          sizes={sizes}
          className="absolute inset-0 size-full object-cover"
          position={designer.position}
        />
      </CardPhoto>
      <div className={CARD_BODY}>
        <div className="flex w-full min-w-0 flex-col gap-0.5">
          <h3 className={clsx(ty("name"), "w-full truncate")}>
            {designer.name}
          </h3>
          <p className={clsx(ty("caption"), "line-clamp-2 w-full")}>
            {designer.city} &middot; {designer.speciality}
          </p>
        </div>
        <Counter
          as="p"
          text={designer.followers}
          className={clsx(ty("captionPrimary"), "w-full truncate")}
        />
        <span className="flex h-11 items-center">
          <span
            data-control=""
            className={clsx(
              ty("label"),
              "inline-flex h-8 items-center rounded-full border border-ln-line px-3",
            )}
          >
            {N_("Follow")}
          </span>
        </span>
      </div>
    </article>
  );
}

/** A feature card: tinted icon, title and one line. */
export function FeatureCard({
  icon,
  title,
  body,
  eyebrow,
  children,
  className,
}: {
  icon: IconName;
  title: string;
  body: string;
  eyebrow?: string;
  children?: ReactNode;
  className?: string;
}) {
  return (
    <article
      className={clsx(
        "flex min-w-0 flex-col items-start gap-3 rounded-[20px] border border-ln-line bg-ln-surface p-6",
        className,
      )}
    >
      <IconWrap name={icon} />
      {eyebrow ? (
        <p className={clsx(ty("eyebrow"), "w-full")}>{eyebrow}</p>
      ) : null}
      <h3 className={clsx(ty("heading"), "w-full")}>{title}</h3>
      <p className={clsx(ty("body"), "w-full")}>{body}</p>
      {children}
    </article>
  );
}

/** Content column of every section: 1200 px, 20 px page margin on phones (R127), 32 from tablets. */
export function Container({
  children,
  className,
}: {
  children: ReactNode;
  className?: string;
}) {
  return (
    <div
      className={clsx(
        "mx-auto w-full max-w-[1264px] px-5 min-[744px]:px-8",
        className,
      )}
    >
      {children}
    </div>
  );
}

export type Tone = "ground" | "surface" | "tint";
/** The landing's section grounds; each blends into the one above it. */
export type Ground = "purple" | "sand" | "ink" | "soft";
const TONES: Record<Tone, string> = {
  ground: "bg-ln-ground",
  surface: "bg-ln-surface",
  tint: "bg-ln-accent-tint",
};

/**
 * A page section: its ground, the 80 px vertical rhythm of the frames, a
 * nav-clear anchor. With `screen` it is at least one screen tall (100svh,
 * 100vh where svh is not supported) with its content centred in it, and grows
 * with taller content, never clipping.
 */
export function Section({
  id,
  ground: own,
  objects,
  tone = "ground",
  tint = false,
  padding = true,
  screen = false,
  fill = false,
  bare = false,
  labelledBy,
  children,
  className,
}: {
  id?: string;
  /** The section's own ground colour (purple, sand, ink or soft); it replaces `tone`. */
  ground?: Ground;
  /** Tailoring objects floating on the section's bare ground. */
  objects?: readonly Placement[];
  tone?: Tone;
  /** The full-bleed accent-tint band of the endings. */
  tint?: boolean;
  /** `false` for a section that sets its own padding. */
  padding?: boolean;
  /** At least one screen tall, content centred. */
  screen?: boolean;
  /** The content takes the section's whole height (a hero whose art fills what the copy leaves). */
  fill?: boolean;
  /** The children run the screen's full width, outside the content column. */
  bare?: boolean;
  labelledBy?: string;
  children: ReactNode;
  className?: string;
}) {
  const ground: Tone = tint ? "tint" : tone;
  return (
    <Reveal
      as="section"
      from="ground"
      id={id}
      aria-labelledby={labelledBy}
      data-section=""
      data-band={tint ? "tint" : undefined}
      data-tone={own ? undefined : ground}
      data-ground={own}
      data-screen={screen || undefined}
      className={clsx(
        "scroll-mt-(--landing-nav-h)",
        padding && "py-16 min-[744px]:py-24 min-[1180px]:py-32",
        screen &&
          "flex min-h-screen flex-col justify-center supports-[height:100svh]:min-h-svh",
        // on a portrait tablet a section is its content, not a screen of its own (the hero stays one)
        !fill && "min-[744px]:portrait:min-h-0!",
        own ? "bg-ln-ground text-ln-text" : TONES[ground],
        className,
      )}
    >
      {own ? (
        <>
          <span data-morph="start" aria-hidden="true" />
          <span data-morph="end" aria-hidden="true" />
        </>
      ) : null}
      <div className="ln-backdrop" aria-hidden="true">
        <Parallax amplitude={90} className="ln-glow" />
      </div>
      {objects ? <Objects items={objects} topFade={id !== "top"} /> : null}
      {bare ? (
        <div className={clsx(objects && "relative z-10")}>{children}</div>
      ) : (
        <Container
          className={clsx(
            objects && "relative z-10",
            fill && "flex min-h-0 flex-1 flex-col",
          )}
        >
          {children}
        </Container>
      )}
    </Reveal>
  );
}
