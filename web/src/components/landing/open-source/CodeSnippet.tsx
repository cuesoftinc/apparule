"use client";

import { N_, tNow } from "@/i18n/marker";
import { Pressable } from "@/components/ui/Pressable";
import {
  useEffect,
  useRef,
  useState,
  type KeyboardEvent,
  type ReactNode,
} from "react";
import clsx from "clsx";
import { copyText } from "@/lib/copy-text";
import { FOCUS, INK, MOTION, TYPE, ty } from "../landing-type";

export interface CodeSnippetTab {
  label: string;
  /** Newline-separated shell commands, one per line. */
  code: string;
}

/** The inset of the chapter's cards: the code card and the map beside it hold their contents 24 in (16 under 360, so the tabs and Copy keep one line). */
export const CARD_INSET = "p-4 min-[360px]:p-6";

const CHIP = clsx(
  "inline-flex h-8 pointer-coarse:h-11 items-center rounded-full px-3 [-webkit-tap-highlight-color:transparent]",
  TYPE.label,
  MOTION,
  FOCUS,
  "cursor-pointer",
);
const CHIP_OFF = clsx(
  INK.text,
  "border border-ln-line hover:bg-ln-accent-tint active:bg-ln-line",
);
const CHIP_ON = clsx(
  INK.onAccent,
  "bg-ln-accent hover:bg-ln-accent-pressed active:bg-ln-accent-pressed ln-press-overlay",
);

/**
 * Code Snippet (Figma): tabs and a Copy chip on a raised card, the commands in Code below,
 * then whatever the card holds under them (`children`). Copy puts the active tab's whole
 * block on the clipboard; the "$ " prompts stay out of it. A command never wraps: where the
 * card is narrower than a line, the commands scroll sideways and take the keyboard focus.
 */
export function CodeSnippet({
  tabs,
  label = N_("Install method"),
  children,
  className,
}: {
  tabs: readonly CodeSnippetTab[];
  label?: string;
  children?: ReactNode;
  className?: string;
}) {
  const [active, setActive] = useState(0);
  const [copied, setCopied] = useState(false);
  const [scrolls, setScrolls] = useState(false);
  const tabRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const linesRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const el = linesRef.current;
    if (!el || typeof ResizeObserver === "undefined") return;
    const read = () => setScrolls(el.scrollWidth > el.clientWidth + 1);
    read();
    const observer = new ResizeObserver(read);
    observer.observe(el);
    return () => observer.disconnect();
  }, [active]);

  async function copy() {
    try {
      await copyText(tabs[active].code);
    } catch {
      // clipboard unavailable: the chip still answers
    }
    setCopied(true);
    setTimeout(() => setCopied(false), 1500);
  }

  function select(index: number) {
    setActive(index);
    setCopied(false);
  }

  function onKeyDown(event: KeyboardEvent, index: number) {
    const last = tabs.length - 1;
    let next: number | null = null;
    if (event.key === "ArrowRight") next = index === last ? 0 : index + 1;
    else if (event.key === "ArrowLeft") next = index === 0 ? last : index - 1;
    else if (event.key === "Home") next = 0;
    else if (event.key === "End") next = last;
    if (next === null) return;
    event.preventDefault();
    select(next);
    tabRefs.current[next]?.focus();
  }

  return (
    <div
      className={clsx(
        "flex min-w-0 flex-col rounded-2xl border border-ln-line bg-ln-raised",
        CARD_INSET,
        className,
      )}
    >
      <div className="flex items-start gap-2">
        <div
          role="tablist"
          aria-label={label}
          className="flex min-w-0 flex-1 gap-2"
        >
          {tabs.map((tab, index) => (
            <Pressable
              key={tab.label}
              ref={(el) => {
                tabRefs.current[index] = el;
              }}
              type="button"
              role="tab"
              aria-selected={index === active}
              tabIndex={index === active ? 0 : -1}
              onClick={() => select(index)}
              onKeyDown={(event) => onKeyDown(event, index)}
              className={clsx(
                CHIP,
                "shrink-0 whitespace-nowrap",
                index === active ? CHIP_ON : CHIP_OFF,
              )}
            >
              {tab.label}
            </Pressable>
          ))}
        </div>
        <Pressable
          type="button"
          aria-label={copied ? N_("Copied") : N_("Copy commands")}
          onClick={copy}
          className={clsx(CHIP, "shrink-0", copied ? CHIP_ON : CHIP_OFF)}
        >
          {copied ? N_("Copied") : N_("Copy")}
        </Pressable>
      </div>
      <div
        ref={linesRef}
        data-code-lines=""
        role="region"
        aria-label={tNow("{name} commands", { name: tabs[active].label })}
        tabIndex={scrolls ? 0 : undefined}
        dir="ltr"
        className={clsx(
          "mt-4 overflow-x-auto rounded-md",
          // a line wider than the card fades out at its edge, so the cut reads as more to scroll to
          scrolls &&
            "[mask-image:linear-gradient(to_right,#000_calc(100%-28px),transparent)]",
          FOCUS,
        )}
      >
        <div className="flex w-max min-w-full flex-col gap-1">
          {tabs[active].code.split("\n").map((line) => (
            <code
              key={line}
              data-code-line=""
              className={clsx(ty("code"), "whitespace-pre")}
            >
              <span className="select-none text-ln-text-2">$ </span>
              {line}
            </code>
          ))}
        </div>
      </div>
      {children ? (
        <div className="mt-5 flex flex-col items-start gap-3">{children}</div>
      ) : null}
    </div>
  );
}
