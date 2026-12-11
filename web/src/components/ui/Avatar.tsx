"use client";

// Avatar — design.md §8.2: size 32 / 44 / 56 / 64 / 96 · ring: none /
// gradient (fresh) / amber / gray · badge: none / designer-verified. Ring
// semantics: story ring (MI-8) and measurement-freshness ring (MI-11) share
// this atom. Initials render when no image URL is provided.
//
// Ring geometry (Figma master, design.md [Decided 2026-07-19]): the photo
// is a square 1:1 box, radius 50%, object-fit cover — never stretched. The
// ring is a SEPARATE circle stroke (2px; 3px at size 96) with a consistent
// 2px clear gap between ring and photo: 32 → 24 photo · 56 → 48 · 64 → 56
// (story rail) · 96 → 86.
import clsx from "clsx";
import Image from "next/image";
import { useState } from "react";
import type { Freshness } from "@/models";
import { useT } from "@/i18n/I18nProvider";
import { VerifiedDisc } from "./VerifiedBadge";

export type AvatarSize = 32 | 40 | 44 | 56 | 64 | 96;
export type AvatarRing = "none" | "gradient" | "amber" | "gray";

/**
 * MI-11 freshness → ring mapping (design.md §2: gradient <30d, amber
 * 30–90d, gray >90d; no measurements reads gray). One mapping for every
 * own-avatar surface — vault header, feed freshness card, own profile.
 */
export function freshnessRing(freshness: Freshness | null): AvatarRing {
  if (freshness === "fresh") return "gradient";
  if (freshness === "aging") return "amber";
  return "gray";
}

export interface AvatarProps {
  size?: AvatarSize;
  ring?: AvatarRing;
  verified?: boolean;
  src?: string | null;
  /** Display or user name — drives alt text + initials fallback. */
  name: string;
  className?: string;
}

function initials(name: string): string {
  return name
    .split(/[\s._-]+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((part) => part[0]?.toUpperCase())
    .join("");
}

export function Avatar({
  size = 44,
  ring = "none",
  verified = false,
  src,
  name,
  className,
}: AvatarProps) {
  const t = useT();
  // A picture that does not load (a signed address that lapsed, a missing
  // object) reads as no picture, so the initials show and never a blank disc.
  const [failed, setFailed] = useState<string | null>(null);
  const shown = src && src !== failed ? src : null;
  // Ring stroke: 2px (3px at 96). The photo box sits inside the stroke and
  // wears a 2px bg border — the clear gap. border-box: photo = box − 4.
  const stroke = size >= 96 ? 3 : 2;
  const box = ring === "none" ? size : size - 2 * stroke;
  // Explicit CSS dimensions — Tailwind preflight (`img { height: auto }`)
  // otherwise overrides the height attribute and the avatar renders at the
  // photo's natural aspect ratio: a lozenge, not a circle (W2.1 live-QA).
  const dimension = { width: box, height: box };
  return (
    <span
      data-ring={ring}
      data-size={size}
      className={clsx("relative inline-block", className)}
    >
      <span
        style={{ width: size, height: size }}
        className={clsx(
          "grid place-items-center rounded-pill",
          ring === "gradient" && "bg-accent-gradient",
          ring === "amber" && "bg-warn",
          ring === "gray" && "bg-border",
        )}
      >
        {shown ? (
          <Image
            src={shown}
            onError={() => setFailed(shown)}
            // An error that fired before the page woke up never reaches onError.
            ref={(img) => {
              if (img?.complete && img.naturalWidth === 0) setFailed(shown);
            }}
            alt={name}
            {...dimension}
            style={dimension}
            className={clsx(
              "rounded-pill object-cover",
              ring !== "none" && "border-2 border-bg",
            )}
          />
        ) : (
          <span
            role="img"
            aria-label={name}
            data-initials={initials(name)}
            style={dimension}
            className={clsx(
              // Figma master (42:189): solid border-token fill, text-2
              // initials (12px at 32 → 28px at 96), drawn as generated content.
              "grid select-none place-items-center rounded-pill bg-border font-semibold text-text-2 before:content-[attr(data-initials)]",
              ring !== "none" && "border-2 border-bg",
              size >= 96
                ? "text-title-lg"
                : size >= 56
                  ? "text-body-lg"
                  : size >= 44
                    ? "text-body"
                    : "text-micro",
            )}
          />
        )}
      </span>
      {verified ? (
        // Figma master: accent-gradient disc, 2px bg keyline, white check,
        // flush to the bottom-right corner (14px at 32/44 → 28px at 96).
        <VerifiedDisc
          label={t("Verified designer")}
          iconSize={size >= 96 ? 17 : size >= 56 ? 12 : 8}
          className={clsx(
            "absolute bottom-0 end-0",
            size >= 96 ? "size-7" : size >= 56 ? "size-5" : "size-3.5",
          )}
        />
      ) : null}
    </span>
  );
}
