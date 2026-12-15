"use client";

import type { CSSProperties } from "react";
import {
  LANDING_PICTURES,
  LANDING_AVIF,
  landingWidths,
  type LandingPicture,
} from "./landing-pictures";
import { landingAsset } from "@/lib/public-asset";
import { useNear } from "./use-near";

/** A transparent 1 by 1 picture: a below-the-fold picture's place until it is near, with nothing to fetch. */
const PLACEHOLDER =
  "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";

interface LandingImageProps {
  picture: LandingPicture;
  alt?: string;
  /** The `sizes` attribute: how wide the picture is laid out. */
  sizes: string;
  /** Above the fold: loaded at once and fetched first. Everything else loads when it is near the screen (use-near.ts). */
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
  const [ref, near] = useNear<HTMLImageElement>();
  const show = eager || near;
  const [width, height] = LANDING_PICTURES[picture];
  const srcSet = landingWidths(picture)
    .map((w) => `${landingAsset(`/landing/${picture}.w${w}.webp`)} ${w}w`)
    .join(", ");
  const style: CSSProperties | undefined = position
    ? { objectPosition: position }
    : undefined;
  const avifSrcSet = LANDING_AVIF.includes(picture)
    ? landingWidths(picture)
        .map((w) => `${landingAsset(`/landing/${picture}.w${w}.avif`)} ${w}w`)
        .join(", ")
    : null;
  const img = (
    // eslint-disable-next-line @next/next/no-img-element -- static host, no optimizer: variants are generated ahead
    <img
      ref={ref}
      src={show ? landingAsset(`/landing/${picture}.w960.webp`) : PLACEHOLDER}
      srcSet={show ? srcSet : undefined}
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
  return avifSrcSet && show ? (
    <picture className="contents">
      <source type="image/avif" srcSet={avifSrcSet} sizes={sizes} />
      {img}
    </picture>
  ) : (
    img
  );
}
