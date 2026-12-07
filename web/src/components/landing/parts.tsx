import type { AnchorHTMLAttributes, ReactNode } from "react";
import clsx from "clsx";
import { CheckMark, Glyph, type GlyphName } from "./landing-glyphs";
import { LandingImage } from "./LandingImage";
import { FOCUS, INK, MOTION, ty } from "./landing-type";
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
      Fits You
    </Pill>
  );
}

/** Round button of the landing: Primary (accent fill), Secondary (raised) and Ghost (accent text). */
export function LandingButton({
  href,
  variant = "primary",
  children,
  className,
  ...rest
}: Omit<AnchorHTMLAttributes<HTMLAnchorElement>, "href"> & {
  href: string;
  variant?: "primary" | "secondary" | "ghost";
}) {
  return (
    <a
      href={href}
      data-variant={variant}
      className={clsx(
        "inline-flex h-[52px] min-w-11 items-center justify-center gap-2 rounded-xl px-5",
        ty("button"),
        MOTION,
        FOCUS,
        "cursor-pointer active:scale-[0.98] motion-reduce:active:scale-100",
        variant === "primary" &&
          "bg-ln-accent text-ln-on-accent hover:bg-ln-accent-pressed",
        variant === "secondary" && "bg-ln-raised text-ln-text hover:bg-ln-line",
        variant === "ghost" &&
          "text-ln-accent-pressed hover:bg-ln-hover active:bg-ln-pressed",
        className,
      )}
      {...rest}
    >
      {children}
    </a>
  );
}

/** The lead under a section title runs as wide as the master's Section Header (900 px). */
const LEAD_MEASURE = "max-w-[900px]";

/** A card's line stops at the master's longest drawn line (about 106 characters), so a full-width card on a tablet never runs longer. */
const BODY_MEASURE = "max-w-[46em]";

export function SectionHeader({
  eyebrow,
  title,
  subtitle,
  center = false,
  titleId,
  headingLevel: Heading = "h2",
}: {
  eyebrow: string;
  title: string;
  subtitle?: string;
  center?: boolean;
  titleId?: string;
  headingLevel?: "h1" | "h2";
}) {
  return (
    <Reveal
      from="group"
      className={clsx(
        "flex flex-col gap-3",
        center ? "items-center text-center" : "items-start",
      )}
    >
      <p className={ty("eyebrow")}>{eyebrow}</p>
      <Heading id={titleId} data-words="" className={ty("section")}>
        <SplitWords text={title} />
      </Heading>
      {subtitle ? (
        <p className={clsx(ty("lead"), LEAD_MEASURE)}>{subtitle}</p>
      ) : null}
    </Reveal>
  );
}

// ---- Cards -----------------------------------------------------------------

const CARD = "overflow-hidden rounded-2xl border border-ln-line bg-ln-surface";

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
          alt={`Photo of ${name}`}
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
// In a post narrower than 352 px (a tablet or small-phone column) the row and
// its actions pad 4 px and the count sits 2 px from its glyph, so the Save
// hanger keeps clear of the counts.
// Display only: no hover, pressed, pointer or focus.
function Action({ glyph, count }: { glyph: GlyphName; count?: string }) {
  return (
    <span className="inline-flex min-h-11 min-w-11 shrink-0 items-center justify-center gap-1 rounded-full p-2.5 @max-[352px]:gap-0.5 @max-[352px]:px-1">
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
  /** Header and picture only, as the hero shows the post. */
  peek?: boolean;
  /** Spans more than one grid row (checked by the grid test). */
  span?: boolean;
}) {
  return (
    <article
      data-span={span || undefined}
      aria-label={`Sample post by ${post.designer}`}
      className={clsx(
        "@container flex min-w-0 flex-col bg-ln-surface",
        className,
      )}
    >
      <header className="flex items-center gap-2 py-0.5 pr-1 pl-3">
        <span className="grid size-11 shrink-0 place-items-center">
          <StoryRing picture="designer-red-gele" name={post.designer} />
        </span>
        <span className="flex min-w-0 flex-1 flex-col">
          <span className={clsx(ty("name"), "truncate")}>{post.designer}</span>
          <span className={clsx(ty("caption"), "truncate")}>{post.place}</span>
        </span>
        <span
          aria-hidden="true"
          className="grid min-h-11 min-w-11 place-items-center"
        >
          <Glyph name="menu" />
        </span>
      </header>
      <div
        className={clsx(
          "w-full overflow-hidden",
          peek ? "aspect-[320/334]" : "aspect-[393/491.25]",
        )}
      >
        <LandingImage
          picture={post.picture}
          alt={post.alt}
          sizes={sizes}
          eager={eager}
          className="size-full object-cover"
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
      <div
        aria-hidden="true"
        className="flex items-center px-1.5 @max-[352px]:px-1"
      >
        <Action glyph="heart" count={post.likes} />
        <Action glyph="comment" count={post.comments} />
        <Action glyph="repost" count={post.reposts} />
        <Action glyph="share" count={post.shares} />
        <span data-spacer="" className="flex-1" />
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

/** The text block under a card photo: the master's Designer Card info height (130) on every card type, so photos side by side are equally tall. */
const CARD_BODY = "flex min-h-[130px] flex-col items-start gap-1 p-3";

/** The last row of a card body: the Follow pill in its 44 px target, the Fits You badge in a 36 px row, so both end on the same line and the text block holds no slack. */
const CARD_ACTION = "mt-auto flex items-center";

/** The photo of a look or designer card: at least `minHeight` (or the `--card-photo` its grid sets, so a wide card keeps the master's proportion and never crops a face), and it takes whatever height the card has beyond its text, so the text always sits at the bottom. */
function CardPhoto({
  minHeight,
  children,
}: {
  minHeight: number;
  children: ReactNode;
}) {
  return (
    <div
      data-photo=""
      className="relative w-full flex-1"
      style={{ minHeight: `max(${minHeight}px, var(--card-photo, 0px))` }}
    >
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
          <Pill className="absolute bottom-1.5 left-2 px-2 py-[3px]">
            Sponsored
          </Pill>
        ) : null}
      </CardPhoto>
      <div className={CARD_BODY}>
        <h3 className={clsx(ty("bodyStrong"), "w-full truncate")}>
          {look.name}
        </h3>
        <p className={clsx(ty("caption"), "w-full truncate")}>
          {look.designer} &middot; {look.city}
        </p>
        <Counter as="p" text={look.price} className={ty("money")} />
        <span className={clsx(CARD_ACTION, "h-9")}>
          <FitsYou />
        </span>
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
          <p className={clsx(ty("caption"), "w-full truncate")}>
            {designer.city} &middot; {designer.speciality}
          </p>
        </div>
        <Counter
          as="p"
          text={designer.followers}
          className={clsx(ty("captionPrimary"), "w-full truncate")}
        />
        <span className={clsx(CARD_ACTION, "h-11")}>
          <span
            data-control=""
            className={clsx(
              ty("label"),
              "inline-flex h-8 items-center rounded-full border border-ln-line px-3",
            )}
          >
            Follow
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
      <p className={clsx(ty("body"), BODY_MEASURE, "w-full")}>{body}</p>
      {children}
    </article>
  );
}

/**
 * Every phone of the landing is the Phone Mockup at one width, so like phones
 * are one size on every screen: two fill the content width on phones (13 px
 * apart), two fill a half column on tablets (16 px apart, beside a 40 px
 * gutter); from 1280 they are 176 px, the most the Trust row holds beside
 * its 400 px copy while each check stays on one line, as the master draws
 * it. `cqw` reads the section's content column (Container).
 */
export const PHONE_SLOT =
  "w-[min(200px,calc((100cqw-13px)/2))] shrink-0 grow-0 min-[744px]:w-[min(200px,calc((100cqw-72px)/4))] xl:w-[176px]";
export const PHONE_SIZES = "(min-width: 1280px) 176px, 200px";
/** The gap between two phones side by side. */
export const PHONE_GAP = "gap-[13px] min-[744px]:gap-4";
/** A row of three phones: centred from tablets; on phones, where three readable phones cannot fit, a row that scrolls sideways edge to edge. */
export const PHONE_RAIL =
  "m-0 flex list-none justify-center p-0 max-[743px]:-mx-4 max-[743px]:snap-x max-[743px]:snap-mandatory max-[743px]:justify-start max-[743px]:overflow-x-auto max-[743px]:overscroll-x-contain max-[743px]:px-4 max-[743px]:[scroll-padding-inline:16px] max-[743px]:[scrollbar-width:none]";

/** Content column of every section: 1200 px, 16 px gutter on phones, 32 from tablets; a size container, so phones size from it. */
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
        "mx-auto w-full max-w-[1264px] px-4 [container-type:inline-size] min-[744px]:px-8",
        className,
      )}
    >
      {children}
    </div>
  );
}

export type Tone = "ground" | "surface" | "tint";
const TONES: Record<Tone, string> = {
  ground: "bg-ln-ground",
  surface: "bg-ln-surface",
  tint: "bg-ln-accent-tint",
};

/** A page section: its ground, the 80 px vertical rhythm of the frames, a nav-clear anchor. */
export function Section({
  id,
  tone,
  labelledBy,
  children,
  className,
}: {
  id?: string;
  tone: Tone;
  labelledBy?: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <Reveal
      as="section"
      from="ground"
      id={id}
      aria-labelledby={labelledBy}
      data-section=""
      data-tone={tone}
      className={clsx(
        "scroll-mt-(--landing-nav-h) py-10 min-[744px]:py-20",
        TONES[tone],
        className,
      )}
    >
      <div className="ln-backdrop" aria-hidden="true">
        <Parallax amplitude={90} className="ln-glow" />
      </div>
      <Container>{children}</Container>
    </Reveal>
  );
}
