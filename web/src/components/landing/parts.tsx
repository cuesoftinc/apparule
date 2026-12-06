import type { ComponentType, ReactNode } from "react";
import clsx from "clsx";
import {
  Bookmark,
  Check,
  Heart,
  House,
  MessageCircle,
  Pencil,
  Repeat2,
  Search,
  Send,
  Shirt,
  ShoppingBag,
  User,
} from "lucide-react";
import { LandingImage } from "./LandingImage";
import { FOCUS, MOTION, TYPE } from "./landing-type";
import { Counter } from "./motion/Counter";
import { Magnetic } from "./motion/Magnetic";
import { Parallax } from "./motion/Parallax";
import { Reveal } from "./motion/Reveal";
import { SplitWords } from "./motion/SplitWords";
import type {
  DesignerContent,
  FeedPostContent,
  LookContent,
} from "./landing-content";

// Stroke icons of the landing (the Figma icon set: 24 px, 1.5 px stroke).
const ICONS = {
  user: User,
  check: Check,
  search: Search,
  shirt: Shirt,
  bag: ShoppingBag,
  send: Send,
  pencil: Pencil,
  home: House,
  bookmark: Bookmark,
} as const;
export type IconName = keyof typeof ICONS;

export function LandingIcon({
  name,
  className,
}: {
  name: IconName;
  className?: string;
}) {
  const Icon: ComponentType<{ className?: string; strokeWidth?: number }> =
    ICONS[name];
  return (
    <Icon
      aria-hidden="true"
      strokeWidth={1.5}
      className={clsx("size-6 text-ln-text", className)}
    />
  );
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
        TYPE.label,
        tone === "fits"
          ? "bg-ln-fits-tint text-ln-fits"
          : "bg-ln-ground text-ln-text",
        className,
      )}
    >
      {children}
    </span>
  );
}

export function FitsYou() {
  return (
    <Pill tone="fits" className="text-ln-fits">
      <Check aria-hidden="true" strokeWidth={2} className="size-3.5" />
      Fits You
    </Pill>
  );
}

/** Round button of the landing: Primary (accent fill) and Secondary (raised). */
export function LandingButton({
  href,
  variant = "primary",
  children,
  className,
}: {
  href: string;
  variant?: "primary" | "secondary";
  children: ReactNode;
  className?: string;
}) {
  return (
    <Magnetic
      href={href}
      className={clsx(
        "inline-flex h-[52px] min-w-11 items-center justify-center gap-2 rounded-xl px-5",
        TYPE.button,
        MOTION,
        FOCUS,
        "active:scale-[0.98] motion-reduce:active:scale-100",
        variant === "primary"
          ? "bg-ln-accent text-ln-on-accent hover:bg-ln-accent-pressed"
          : "bg-ln-raised text-ln-text hover:bg-ln-line",
        className,
      )}
    >
      {children}
    </Magnetic>
  );
}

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
  subtitle: string;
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
      <p className={TYPE.eyebrow}>{eyebrow}</p>
      <Heading id={titleId} data-words="" className={TYPE.section}>
        <SplitWords text={title} />
      </Heading>
      <p className={clsx(TYPE.lead, "max-w-[900px]")}>{subtitle}</p>
    </Reveal>
  );
}

// ---- Cards -----------------------------------------------------------------

const CARD = "overflow-hidden rounded-2xl border border-ln-line bg-ln-surface";

/** A story ring (the stitched ring of the logo) around a small avatar. */
function StoryRing({ picture }: { picture: DesignerContent["picture"] }) {
  return (
    <span
      aria-hidden="true"
      className="grid size-8 shrink-0 place-items-center rounded-full border-2 border-dashed border-ln-accent"
    >
      <span className="size-6 overflow-hidden rounded-full border border-ln-line">
        <LandingImage
          picture={picture}
          sizes="24px"
          className="size-full object-cover"
          position="50% 30%"
        />
      </span>
    </span>
  );
}

function Action({
  icon: Icon,
  count,
}: {
  icon: ComponentType<{ className?: string; strokeWidth?: number }>;
  count?: string;
}) {
  return (
    <span className="inline-flex min-h-11 min-w-11 items-center justify-center gap-1 rounded-full p-2.5">
      <Icon
        aria-hidden="true"
        strokeWidth={1.5}
        className="size-6 text-ln-text"
      />
      {count ? (
        <Counter
          text={count}
          className="font-ln-display text-[14px] leading-5 font-medium text-ln-text"
        />
      ) : null}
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
      className={clsx("flex min-w-0 flex-col bg-ln-surface", className)}
    >
      <header className="flex items-center gap-2 py-0.5 pr-1 pl-3">
        <span className="grid size-11 shrink-0 place-items-center">
          <StoryRing picture="designer-red-gele" />
        </span>
        <span className="flex min-w-0 flex-1 flex-col">
          <span className={clsx(TYPE.name, "truncate")}>{post.designer}</span>
          <span className={clsx(TYPE.caption, "truncate")}>{post.place}</span>
        </span>
        <span
          aria-hidden="true"
          className="grid min-h-11 min-w-11 place-items-center"
        >
          <svg
            viewBox="0 0 24 24"
            className="size-6 text-ln-text"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.5"
            strokeLinecap="round"
          >
            <path d="M6 9h12M10 15h8" />
          </svg>
        </span>
      </header>
      <div
        className={clsx(
          "w-full overflow-hidden",
          peek ? "aspect-[320/334]" : "aspect-[393/491]",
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
      <div className="flex items-center px-1.5">
        <Action icon={Heart} count={post.likes} />
        <Action icon={MessageCircle} count={post.comments} />
        <Action icon={Repeat2} />
        <Action icon={Send} />
        <span className="flex-1" />
        <Action icon={Bookmark} />
      </div>
      <div className="flex items-center gap-2 px-4 pt-1 pb-2">
        <Counter text={post.price} className={TYPE.price} />
        <span className={clsx(TYPE.caption, "whitespace-nowrap")}>
          {post.aboutPrice}
        </span>
        <FitsYou />
      </div>
      <p className={clsx(TYPE.body, "px-4 text-ln-text")}>{post.caption}</p>
      {post.commentsLink ? (
        <p className={clsx(TYPE.caption, "flex min-h-11 items-center px-4")}>
          {post.commentsLink}
        </p>
      ) : null}
      {post.age ? (
        <p className={clsx(TYPE.caption, "px-4 pb-4")}>{post.age}</p>
      ) : null}
    </>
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
      <div className="relative w-full shrink-0" style={{ height: imageHeight }}>
        <LandingImage
          picture={look.picture}
          alt={look.alt}
          sizes={sizes}
          className="size-full object-cover"
          position={look.position}
        />
        {sponsored ? (
          <Pill className="absolute bottom-2 left-2 px-2 py-[3px]">
            Sponsored
          </Pill>
        ) : null}
      </div>
      <div className="flex flex-1 flex-col items-start gap-1 p-3">
        <h3 className={clsx(TYPE.bodyStrong, "w-full truncate")}>
          {look.name}
        </h3>
        <p className={clsx(TYPE.caption, "w-full truncate")}>
          {look.designer} &middot; {look.city}
        </p>
        <Counter as="p" text={look.price} className={TYPE.money} />
        <FitsYou />
      </div>
    </article>
  );
}

/** A designer card: picture, name, city, followers and a Follow pill (display only). */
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
      <div className="w-full shrink-0" style={{ height: imageHeight }}>
        <LandingImage
          picture={designer.picture}
          alt={designer.alt}
          sizes={sizes}
          className="size-full object-cover"
          position={designer.position}
        />
      </div>
      <div className="flex flex-1 flex-col items-start gap-1 p-3">
        <h3 className={TYPE.bodyStrong}>{designer.name}</h3>
        <p className={TYPE.caption}>Designer &middot; {designer.city}</p>
        <Counter
          as="p"
          text={designer.followers}
          className={clsx(TYPE.caption, "text-ln-text")}
        />
        <span
          data-pop=""
          className={clsx(
            TYPE.label,
            "mt-1 inline-flex h-8 items-center rounded-full border border-ln-line px-3",
          )}
        >
          Follow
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
        <p className={clsx(TYPE.eyebrow, "w-full")}>{eyebrow}</p>
      ) : null}
      <h3 className={clsx(TYPE.heading, "w-full")}>{title}</h3>
      <p className={clsx(TYPE.body, "w-full")}>{body}</p>
      {children}
    </article>
  );
}

/** Content column of every section: 1200 px, 16 px gutter on phones, 32 from tablets. */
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
        "mx-auto w-full max-w-[1264px] px-4 min-[744px]:px-8",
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
