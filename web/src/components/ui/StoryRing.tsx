"use client";

// StoryRing — Figma "Story Ring" (276:910): the ring around an avatar.
// Kinds Unseen (violet ring), Seen (hairline ring), Live (violet ring + red
// LIVE badge), Own Add (own avatar + plus badge); sizes L 72, M 56, S 32.
import clsx from "clsx";
import type { ReactNode } from "react";
import Image from "next/image";
import { Plus } from "@/components/icons/first-load";
import { DefaultAvatarArt } from "./DefaultAvatarArt";
import { useT } from "@/i18n/I18nProvider";

export type StoryRingKind = "unseen" | "seen" | "live" | "own-add";
export type StoryRingSize = 32 | 56 | 72;

export interface StoryRingProps {
  kind: StoryRingKind;
  size?: StoryRingSize;
  /** The web profile header: from 744 the ring draws 120 px (photo 104). */
  wide?: boolean;
  name: string;
  src?: string | null;
  /** Ring width in px, where a Figma master draws it differently from the default. */
  stroke?: number;
  /** The photo, drawn by the caller (the landing's own picture files); replaces `src`. */
  children?: ReactNode;
  className?: string;
}

export function LiveBadge({ className }: { className?: string }) {
  const t = useT();
  return (
    <span
      className={clsx(
        "flex h-6 items-center gap-1 rounded-pill bg-live px-2 text-micro font-semibold text-on-media",
        className,
      )}
    >
      <span className="size-1.5 rounded-pill bg-on-media" aria-hidden />

      {t("LIVE")}
    </span>
  );
}

export function StoryRing({
  kind,
  size = 72,
  wide = false,
  src,
  stroke: strokeWidth,
  children,
  className,
}: StoryRingProps) {
  const ringed = kind !== "own-add";
  const stroke = strokeWidth ?? (size === 72 ? 3 : size === 56 ? 2.5 : 1.5);
  const inset = size === 72 ? 6 : size === 56 ? 5 : 4;
  const photo = ringed ? size - inset * 2 : size;
  // !important beats the inline phone size from 744 only.
  const widePhoto = ringed ? "md:!size-[104px]" : "md:!size-[120px]";
  return (
    <span
      data-kind={kind}
      data-size={size}
      data-wide={wide || undefined}
      style={{ width: size, height: size }}
      className={clsx(
        "relative inline-grid shrink-0 place-items-center",
        wide && "md:!size-[120px]",
        className,
      )}
    >
      {ringed ? (
        <span
          aria-hidden
          style={{ borderWidth: stroke }}
          className={clsx(
            "absolute inset-0 rounded-pill border-solid",
            wide && "md:!border-4",
            kind === "seen" ? "border-border" : "border-accent",
          )}
        />
      ) : null}
      <span
        style={{ width: photo, height: photo }}
        className={clsx(
          "relative grid place-items-center overflow-hidden rounded-pill border border-border bg-raised",
          wide && widePhoto,
        )}
      >
        {children ? (
          children
        ) : src ? (
          <Image
            src={src}
            alt=""
            width={photo}
            height={photo}
            // the phone picks the same file as before; from 744 the 120 px one
            sizes={
              wide
                ? `(min-width: 744px) ${ringed ? 104 : 120}px, ${photo}px`
                : undefined
            }
            style={{ width: photo, height: photo }}
            className={clsx("object-cover", wide && widePhoto)}
          />
        ) : (
          <DefaultAvatarArt className={clsx(wide && widePhoto)} />
        )}
      </span>
      {kind === "live" ? (
        <LiveBadge className="absolute -bottom-1 start-1/2 -translate-x-1/2 rtl:translate-x-1/2" />
      ) : null}
      {kind === "own-add" ? (
        <span
          aria-hidden
          className="absolute bottom-0 end-0 grid size-[22px] place-items-center rounded-pill border-2 border-bg bg-text text-bg"
        >
          <Plus size={12} />
        </span>
      ) : null}
    </span>
  );
}
