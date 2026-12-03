import {
  A_PATH,
  LETTERS_PATH,
  MARK_VIEW_BOX,
  RING_PATH,
  WORDMARK_VIEW_BOX,
} from "./brandArt";

// BrandWordmark / BrandMark — the Story logo (design.md §2, rulings C28 to
// C30): an "a" stepping out of a stitched story ring. The wordmark is one
// word, "(a)pparule": the ring-a takes the place of the leading letter.
// Inline outlined paths, so no font loads and both deployments show the
// same logo. Size with a height class (`h-7 w-auto`); the viewBox keeps the
// aspect ratio. Source SVGs: public/brand/.

interface BrandArtProps {
  className?: string;
  /** Accessible name; defaults to the product name. */
  title?: string;
}

/** The full wordmark: Violet ring-a, Ink lettering (Light); Violet Dark and Mist (Dark). */
export function BrandWordmark({
  className,
  title = "Apparule",
}: BrandArtProps) {
  return (
    <svg
      xmlns="http://www.w3.org/2000/svg"
      viewBox={WORDMARK_VIEW_BOX}
      role="img"
      aria-label={title}
      className={className}
    >
      <title>{title}</title>
      <path d={RING_PATH} className="fill-brand-mark" />
      <path d={A_PATH} className="fill-brand-mark" />
      <path d={LETTERS_PATH} className="fill-brand-ink" />
    </svg>
  );
}

/** The ring-a mark alone: the collapsed NavRail head. */
export function BrandMark({ className, title = "Apparule" }: BrandArtProps) {
  return (
    <svg
      xmlns="http://www.w3.org/2000/svg"
      viewBox={MARK_VIEW_BOX}
      role="img"
      aria-label={title}
      className={className}
    >
      <title>{title}</title>
      <path d={RING_PATH} className="fill-brand-mark" />
      <path d={A_PATH} className="fill-brand-mark" />
    </svg>
  );
}
