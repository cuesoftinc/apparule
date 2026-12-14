import type { CSSProperties } from "react";
import {
  LANDING_PICTURES,
  LANDING_WIDTHS,
  type LandingPicture,
} from "./landing-pictures";
import { landingAsset } from "@/lib/landing-asset";

interface LandingImageProps {
  picture: LandingPicture;
  alt?: string;
  /** The `sizes` attribute: how wide the picture is laid out. */
  sizes: string;
  /** Above the fold: loaded at once and fetched first. Everything else is lazy. */
  eager?: boolean;
  className?: string;
  /** Where the picture is anchored inside its frame, e.g. "50% 20%". */
  position?: string;
}

// A picture of the landing: pre-generated WebP variants (the host serves
// static files only, so there is no runtime optimizer), the intrinsic size
// on the tag so nothing shifts, and the frame decides the crop with
// object-fit: cover.
export function LandingImage({
  picture,
  alt = "",
  sizes,
  eager = false,
  className,
  position,
}: LandingImageProps) {
  const [width, height] = LANDING_PICTURES[picture];
  const srcSet = LANDING_WIDTHS.map(
    (w) => `${landingAsset(`/landing/${picture}.w${w}.webp`)} ${w}w`,
  ).join(", ");
  const style: CSSProperties | undefined = position
    ? { objectPosition: position }
    : undefined;
  return (
    // eslint-disable-next-line @next/next/no-img-element -- static host, no optimizer: variants are generated ahead
    <img
      src={landingAsset(`/landing/${picture}.w960.webp`)}
      srcSet={srcSet}
      sizes={sizes}
      width={width}
      height={height}
      alt={alt}
      loading={eager ? "eager" : "lazy"}
      fetchPriority={eager ? "high" : "auto"}
      decoding="async"
      draggable={false}
      className={className}
      style={style}
    />
  );
}
