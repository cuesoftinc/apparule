"use client";

// Appearance (B7): System, Light or Dark, kept on the device. Radio rows
// with arrow-key movement; no native radio.
import { useRef } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { type ThemePreference, useTheme } from "@/design/ThemeProvider";
import { PaneHeader } from "./PaneParts";
import { SETTINGS_HOME } from "./settings-nav";

const OPTIONS: { value: ThemePreference; title: string; detail?: string }[] = [
  { value: "system", title: "System", detail: "Match your device" },
  { value: "light", title: "Light" },
  { value: "dark", title: "Dark" },
];

export function AppearancePane() {
  const { preference, setPreference } = useTheme();
  const router = useRouter();
  const refs = useRef<(HTMLButtonElement | null)[]>([]);

  const move = (from: number, step: number) => {
    const next = (from + step + OPTIONS.length) % OPTIONS.length;
    setPreference(OPTIONS[next].value);
    refs.current[next]?.focus();
  };

  return (
    <section
      aria-label="Appearance"
      className="flex min-w-0 flex-1 flex-col"
      data-testid="appearance-pane"
    >
      <PaneHeader
        title="Appearance"
        onBack={() => router.push(SETTINGS_HOME)}
        hideBackOnWide
      />
      <div
        role="radiogroup"
        aria-label="Theme"
        className="flex flex-col px-4 pt-4"
      >
        {OPTIONS.map((option, index) => {
          const checked = preference === option.value;
          return (
            <button
              key={option.value}
              ref={(el) => {
                refs.current[index] = el;
              }}
              type="button"
              role="radio"
              aria-checked={checked}
              tabIndex={checked ? 0 : -1}
              onClick={() => setPreference(option.value)}
              onKeyDown={(e) => {
                if (e.key === "ArrowDown" || e.key === "ArrowRight") {
                  e.preventDefault();
                  move(index, 1);
                } else if (e.key === "ArrowUp" || e.key === "ArrowLeft") {
                  e.preventDefault();
                  move(index, -1);
                }
              }}
              className={clsx(
                "flex min-h-14 w-full cursor-pointer items-center gap-3 border-b border-border px-3 py-2 text-left",
                "transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none",
              )}
            >
              <span
                aria-hidden
                className={clsx(
                  "grid size-5 shrink-0 place-items-center rounded-pill border-2",
                  checked ? "border-accent-start" : "border-text-2/50",
                )}
              >
                {checked ? (
                  <span className="size-2.5 rounded-pill bg-accent-start" />
                ) : null}
              </span>
              <span className="flex flex-col">
                <span className="text-body-lg text-text">{option.title}</span>
                {option.detail ? (
                  <span className="text-caption text-text-2">
                    {option.detail}
                  </span>
                ) : null}
              </span>
            </button>
          );
        })}
      </div>
    </section>
  );
}
