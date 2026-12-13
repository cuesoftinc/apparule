"use client";

// Choice Rows (Figma Web 12): a radio list, a hairline between rows, the
// whole row the target. Roving focus with the arrow keys; no native input.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { useRef } from "react";
import { Bone } from "@/components/ui/Skeleton";
import { useT } from "@/i18n/I18nProvider";

export interface Choice {
  key: string;
  label: string;
}

export interface ChoiceListProps {
  label: string;
  choices: Choice[];
  value: string | null;
  onChange: (key: string) => void;
}

export function ChoiceList({
  label,
  choices,
  value,
  onChange,
}: ChoiceListProps) {
  const refs = useRef<(HTMLButtonElement | null)[]>([]);
  const focusable = value ?? choices[0]?.key;

  const move = (from: number, step: number) => {
    const next = (from + step + choices.length) % choices.length;
    onChange(choices[next].key);
    refs.current[next]?.focus();
  };

  return (
    <div role="radiogroup" aria-label={label} className="flex flex-col">
      {choices.map((choice, i) => {
        const selected = value === choice.key;
        return (
          <Pressable
            key={choice.key}
            ref={(node) => {
              refs.current[i] = node;
            }}
            type="button"
            role="radio"
            aria-checked={selected}
            tabIndex={choice.key === focusable ? 0 : -1}
            onClick={() => onChange(choice.key)}
            onKeyDown={(e) => {
              if (e.key === "ArrowDown" || e.key === "ArrowRight") {
                e.preventDefault();
                move(i, 1);
              } else if (e.key === "ArrowUp" || e.key === "ArrowLeft") {
                e.preventDefault();
                move(i, -1);
              }
            }}
            className={clsx(
              "flex h-[53px] w-full cursor-pointer items-center gap-3 border-b border-border px-page text-start",
              "transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none",
            )}
          >
            <span
              aria-hidden
              className={clsx(
                "grid size-6 shrink-0 place-items-center rounded-pill border-[1.5px] transition-colors duration-120 ease-standard motion-reduce:transition-none",
                selected ? "border-accent-start" : "border-line-strong",
              )}
            >
              <span
                className={clsx(
                  "size-3 rounded-pill bg-accent-start transition-transform duration-120 ease-standard motion-reduce:transition-none",
                  selected ? "scale-100" : "scale-0",
                )}
              />
            </span>
            <span className="text-body font-semibold text-text">
              {choice.label}
            </span>
          </Pressable>
        );
      })}
    </div>
  );
}

/** Loading rows: a disc and a bar, as many as the list has. */
export function ChoiceListSkeleton({ rows }: { rows: number }) {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Sending your report")}
      className="flex flex-col"
    >
      {Array.from({ length: rows }, (_, i) => (
        <div key={i} className="flex h-[54px] items-center gap-3 px-page">
          <Bone className="size-6 shrink-0 rounded-pill" />
          <Bone className="h-3 w-[190px] max-w-full rounded-pill" />
        </div>
      ))}
    </div>
  );
}
