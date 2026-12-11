import type { HTMLAttributes, ReactNode } from "react";
import clsx from "clsx";
import { Glyph, type GlyphName } from "./landing-glyphs";
import { LandingImage } from "./LandingImage";
import { ty } from "./landing-type";
import { Counter } from "./motion/Counter";
import { FitsYou, Pill } from "./parts";
import type {
  DesignerContent,
  FeedPostContent,
  LookContent,
} from "./landing-content";

// The app's cards as samples (Figma Feed Post, Look Card, Designer Card):
// display only, nothing to tap, hover or press; numbers are their final text
// (a card asked to `count` counts its price or followers up once, when reached). They keep the Figma components' own type: the cards grow, their
// text does not.
/** The one card frame (§1.4): surface, a 1 px hairline, radius 20, the picture flush and clipped by the card. */
export const CARD =
  "overflow-hidden rounded-(--ln-radius-card) border border-ln-line bg-ln-surface";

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
// Display only: no hover, pressed, pointer or focus.
function Action({ glyph, count }: { glyph: GlyphName; count?: string }) {
  return (
    <span
      data-display=""
      className="inline-flex min-h-11 min-w-11 items-center justify-center gap-1 rounded-full p-2.5"
    >
      <Glyph name={glyph} />
      {count ? <span className={ty("count")}>{count}</span> : null}
    </span>
  );
}

/** A feed post of the app, shown as a sample in the one card frame: display only, nothing to tap. Other attributes (the geometry guard's marks) go on the frame. */
export function FeedPost({
  post,
  eager = false,
  sizes,
  className,
  peek = false,
  stretch = false,
  count = false,
  ...marks
}: Omit<HTMLAttributes<HTMLElement>, "className" | "children"> & {
  post: FeedPostContent;
  eager?: boolean;
  sizes: string;
  className?: string;
  /** Header and picture only, as the hero shows the post. */
  peek?: boolean;
  /** From 744 to 833 the picture takes the height the post is given beyond its text (it stands beside 4:5 tiles there). */
  stretch?: boolean;
  /** The price counts up once when reached. */
  count?: boolean;
}) {
  return (
    <article
      {...marks}
      data-display=""
      aria-label={`Sample post by ${post.designer}`}
      className={clsx(CARD, "flex min-w-0 flex-col", className)}
    >
      <header className="flex items-center gap-2 py-0.5 pe-1 ps-3">
        <span className="grid size-11 shrink-0 place-items-center">
          <StoryRing picture="designer-red-gele" name={post.designer} />
        </span>
        <span className="flex min-w-0 flex-1 flex-col">
          <span className={clsx(ty("name"), "truncate")}>{post.designer}</span>
          <span className={clsx(ty("cardCaption"), "truncate")}>
            {post.place}
          </span>
        </span>
        <span
          aria-hidden="true"
          className="grid min-h-11 min-w-9 place-items-center"
        >
          <Glyph name="menu" />
        </span>
      </header>
      <div
        data-post-photo=""
        className={clsx(
          "relative w-full overflow-hidden",
          peek ? "aspect-[320/334]" : "aspect-[393/491.25]",
          stretch &&
            "min-[744px]:max-[834px]:aspect-auto min-[744px]:max-[834px]:min-h-0 min-[744px]:max-[834px]:flex-1",
        )}
      >
        <LandingImage
          picture={post.picture}
          alt={post.alt}
          sizes={sizes}
          eager={eager}
          className="absolute inset-0 size-full object-cover"
          position={post.position}
        />
      </div>
      {peek ? null : <PostFooter post={post} count={count} />}
    </article>
  );
}

function PostFooter({
  post,
  count,
}: {
  post: FeedPostContent;
  count: boolean;
}) {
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
        {count ? (
          <Counter text={post.price} className={ty("price")} />
        ) : (
          <span className={ty("price")}>{post.price}</span>
        )}
        <span className={clsx(ty("cardCaption"), "whitespace-nowrap")}>
          {post.aboutPrice}
        </span>
        <FitsYou />
      </div>
      <p className={clsx(ty("bodyPrimary"), "px-4 text-pretty")}>
        {post.caption}
      </p>
      {post.commentsLink ? (
        <p
          className={clsx(ty("cardCaption"), "flex min-h-11 items-center px-4")}
        >
          {post.commentsLink}
        </p>
      ) : null}
      {post.age ? (
        <p className={clsx(ty("cardCaption"), "px-4 pb-4")}>{post.age}</p>
      ) : null}
    </>
  );
}

/**
 * How a card photo takes its height: "fill" takes whatever height the card
 * has beyond its text (at least `minHeight`), so cards stretched side by side
 * keep equal pictures; "portrait" is 4:5 at every width; "beside" is 4:5
 * under 834 and fills from 834, where the tiles beside the Marketplace post
 * stretch to its height (from 744 to 833 the post stretches to them).
 */
export type CardPhotoShape = "fill" | "portrait" | "beside";

const PHOTO_SHAPE: Record<CardPhotoShape, string> = {
  fill: "flex-1",
  portrait: "aspect-[4/5] flex-none",
  beside: "aspect-[4/5] flex-none min-[834px]:aspect-auto min-[834px]:flex-1",
};

/** The photo of a look or designer card, its text always at the bottom. */
function CardPhoto({
  minHeight,
  shape,
  children,
}: {
  minHeight: number;
  shape: CardPhotoShape;
  children: ReactNode;
}) {
  return (
    <div
      data-photo=""
      className={clsx("relative w-full", PHOTO_SHAPE[shape])}
      style={shape === "portrait" ? undefined : { minHeight }}
    >
      {children}
    </div>
  );
}

/**
 * The text block under the photo of a look or designer card. Both kinds
 * share one structure, so cards side by side are equally tall and hold no
 * space under their content: the title, the caption, then a pair 50 tall
 * (the price over Fits You, or the followers over Follow), with one padding
 * all round. The card's own width sets the rest (a container query): from
 * 175 the caption is one line, under it its two parts take a line each;
 * under 162 the padding is 8, not 12; under 170 a title may take two lines
 * and every title keeps room for two (the longest title, 146 wide, needs a
 * card 170 wide at padding 12). Nothing is cut short.
 */
const CARD_BODY = "flex w-full flex-col items-start gap-1 p-3 @max-[162px]:p-2";

const CARD_TITLE =
  "w-full truncate @max-[169px]:min-h-10 @max-[169px]:whitespace-normal @max-[169px]:text-balance";

/** The caption: its two parts on one line, or on a line each where the card is narrow. */
function CardCaption({ parts }: { parts: readonly [string, string] }) {
  const part = "@max-[174px]:block @max-[174px]:truncate";
  return (
    <p className={clsx(ty("cardCaption"), "w-full truncate")}>
      <span className={part}>{parts[0]}</span>
      <span className="@max-[174px]:hidden"> &middot; </span>
      <span className={part}>{parts[1]}</span>
    </p>
  );
}

/** A look card: picture, name, designer and city, price, the Fits You badge. */
export function LookCard({
  look,
  sponsored = false,
  imageHeight = 124,
  photo = "fill",
  sizes,
  count = false,
}: {
  look: LookContent;
  sponsored?: boolean;
  imageHeight?: number;
  photo?: CardPhotoShape;
  sizes: string;
  /** The price counts up once when reached. */
  count?: boolean;
}) {
  return (
    <article
      data-display=""
      className={clsx(CARD, "@container flex h-full min-w-0 flex-col")}
    >
      <CardPhoto minHeight={imageHeight} shape={photo}>
        <LandingImage
          picture={look.picture}
          alt={look.alt}
          sizes={sizes}
          className="absolute inset-0 size-full object-cover"
          position={look.position}
        />
        {sponsored ? (
          <Pill className="absolute bottom-1.5 start-2 px-2 py-1">
            Sponsored
          </Pill>
        ) : null}
      </CardPhoto>
      <div data-fit="" className={CARD_BODY}>
        <h3 className={clsx(ty("bodyStrong"), CARD_TITLE)}>{look.name}</h3>
        <CardCaption parts={[look.designer, look.city]} />
        <div className="flex flex-col items-start gap-1">
          {count ? (
            <Counter as="p" text={look.price} className={ty("money")} />
          ) : (
            <p className={ty("money")}>{look.price}</p>
          )}
          <FitsYou />
        </div>
      </div>
    </article>
  );
}

/** A designer card (Figma Designer Card): picture, name over city and speciality, followers, a Follow pill (display only). */
export function DesignerCard({
  designer,
  imageHeight = 124,
  photo = "fill",
  sizes,
  count = false,
}: {
  designer: DesignerContent;
  imageHeight?: number;
  photo?: CardPhotoShape;
  sizes: string;
  /** The follower figure counts up once when reached. */
  count?: boolean;
}) {
  return (
    <article
      data-display=""
      className={clsx(CARD, "@container flex h-full min-w-0 flex-col")}
    >
      <CardPhoto minHeight={imageHeight} shape={photo}>
        <LandingImage
          picture={designer.picture}
          alt={designer.alt}
          sizes={sizes}
          className="absolute inset-0 size-full object-cover"
          position={designer.position}
        />
      </CardPhoto>
      <div data-fit="" className={CARD_BODY}>
        <h3 className={clsx(ty("name"), CARD_TITLE)}>{designer.name}</h3>
        <CardCaption parts={[designer.city, designer.speciality]} />
        <div className="flex w-full flex-col items-start gap-0.5">
          {count ? (
            <Counter
              as="p"
              text={designer.followers}
              className={clsx(ty("captionPrimary"), "w-full truncate")}
            />
          ) : (
            <p className={clsx(ty("captionPrimary"), "w-full truncate")}>
              {designer.followers}
            </p>
          )}
          <span
            data-display=""
            className={clsx(
              ty("label"),
              "inline-flex h-8 items-center rounded-full border border-ln-line px-3",
            )}
          >
            Follow
          </span>
        </div>
      </div>
    </article>
  );
}
