"use client";

import { useRef, useState, type KeyboardEvent } from "react";
import clsx from "clsx";
import { copyText } from "@/lib/copy-text";
import { FOCUS, INK, MOTION, TYPE, ty } from "../landing-type";

export interface CodeSnippetTab {
  label: string;
  /** Newline-separated shell commands, one per line. */
  code: string;
}

const CHIP = clsx(
  "inline-flex h-8 items-center rounded-full px-3 [-webkit-tap-highlight-color:transparent]",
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
 * Code Snippet (Figma): tabs and a Copy chip on a raised card, the commands in Code below.
 * Copy puts the active tab's whole block on the clipboard; the "$ " prompts stay out of it.
 */
export function CodeSnippet({
  tabs,
  label = "Install method",
}: {
  tabs: readonly CodeSnippetTab[];
  label?: string;
}) {
  const [active, setActive] = useState(0);
  const [copied, setCopied] = useState(false);
  const tabRefs = useRef<(HTMLButtonElement | null)[]>([]);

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
    <div className="rounded-[20px] border border-ln-line bg-ln-raised px-4 pb-5 pt-2">
      <div className="flex items-center gap-2">
        <div
          role="tablist"
          aria-label={label}
          className="flex flex-1 flex-wrap"
        >
          {tabs.map((tab, index) => (
            <button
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
                "my-1.5 cursor-pointer",
                index === active ? CHIP_ON : CHIP_OFF,
              )}
            >
              {tab.label}
            </button>
          ))}
        </div>
        <button
          type="button"
          aria-label={copied ? "Copied" : "Copy commands"}
          onClick={copy}
          className={clsx(
            CHIP,
            "my-1.5 shrink-0 cursor-pointer",
            copied ? CHIP_ON : CHIP_OFF,
          )}
        >
          {copied ? "Copied" : "Copy"}
        </button>
      </div>
      <div className="mt-3 flex flex-col gap-1 px-1">
        {tabs[active].code.split("\n").map((line) => (
          <code
            key={line}
            className={clsx(
              ty("code"),
              "whitespace-pre-wrap [overflow-wrap:anywhere]",
            )}
          >
            <span className="select-none text-ln-text-2">$ </span>
            {line}
          </code>
        ))}
      </div>
    </div>
  );
}
