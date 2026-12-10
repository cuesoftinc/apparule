"use client";

// The parts a story card shares across an account's stories and a sponsored
// group: progress segments, the round icon control and the dimmed side card.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import Image from "next/image";
import { useEffect, useState, type ReactNode } from "react";
import { useT } from "@/i18n/I18nProvider";

export function Segments({
  count,
  current,
  progress,
  reduced,
  floating = false,
}: {
  count: number;
  current: number;
  progress: number;
  reduced: boolean;
  floating?: boolean;
}) {
  const t = useT();
  return (
    <div
      role="progressbar"
      aria-label={t("Story progress")}
      aria-valuemin={0}
      aria-valuemax={count}
      aria-valuenow={current + 1}
      className={clsx(
        "z-20 flex gap-1.5",
        floating ? "relative" : "absolute inset-x-4 top-2",
      )}
    >
      {Array.from({ length: count }, (_, i) => {
        const fill = i < current ? 1 : i === current ? progress : 0;
        return (
          <span
            key={i}
            className="h-0.5 flex-1 overflow-hidden rounded-pill bg-media-track"
          >
            <span
              data-testid={i === current ? "segment-current" : undefined}
              style={{
                width: `${(reduced && i === current ? 1 : fill) * 100}%`,
              }}
              className="block h-full bg-on-media"
            />
          </span>
        );
      })}
    </div>
  );
}

export function IconControl({
  label,
  onClick,
  disabled,
  pressed,
  children,
}: {
  label: string;
  onClick: () => void;
  disabled?: boolean;
  pressed?: boolean;
  children: ReactNode;
}) {
  return (
    <Pressable
      type="button"
      aria-label={label}
      aria-pressed={pressed}
      disabled={disabled}
      onClick={onClick}
      className="relative z-20 grid size-11 shrink-0 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-on-media/10 active:bg-on-media/20 disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none"
    >
      {children}
    </Pressable>
  );
}

export function SideCard({
  url,
  side,
  onClick,
}: {
  url: string | null;
  side: "left" | "right";
  onClick: () => void;
}) {
  const t = useT();
  if (!url) return null;
  return (
    <Pressable
      type="button"
      aria-label={side === "left" ? t("Previous account") : t("Next account")}
      onClick={onClick}
      className={clsx(
        "absolute top-1/2 hidden -translate-y-1/2 cursor-pointer overflow-hidden rounded-card opacity-60 transition-opacity duration-120 ease-standard hover:opacity-80 motion-reduce:transition-none md:block",
        "h-[calc(var(--card-h)*0.77)] w-[calc(var(--card-h)*0.77*0.5625)]",
        side === "left"
          ? "end-[calc(50%+var(--card-h)*0.5625/2+48px)]"
          : "start-[calc(50%+var(--card-h)*0.5625/2+48px)]",
      )}
    >
      <Image src={url} alt="" fill sizes="320px" className="object-cover" />
      <span aria-hidden className="absolute inset-0 bg-immersive/40" />
    </Pressable>
  );
}

export function usePrefersReducedMotion(): boolean {
  const [reduced, setReduced] = useState(false);
  useEffect(() => {
    const query = window.matchMedia("(prefers-reduced-motion: reduce)");
    const update = () => setReduced(query.matches);
    update();
    query.addEventListener("change", update);
    return () => query.removeEventListener("change", update);
  }, []);
  return reduced;
}
