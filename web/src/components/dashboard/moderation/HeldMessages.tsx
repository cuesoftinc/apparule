"use client";

// The evidence hold of a message or conversation report
// (flows/trust-safety.md §2): the held lines, the reported one marked. On a
// conversation report staff pick the lines Remove Messages takes and the
// member the account actions act on.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Check, MessageSquare, User } from "lucide-react";
import type { EvidenceLine } from "@/models";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

const KIND_TEXT: Record<string, string> = {
  image: N_("Photo"),
  shared_post: N_("Shared a look"),
  shared_reel: N_("Shared a Reel"),
  shared_story: N_("Shared a story"),
  story_reply: N_("Replied to a story"),
};

/** What a held line says: its text, else what it carried. */
export function lineText(line: EvidenceLine): string {
  return line.body ?? KIND_TEXT[line.kind] ?? tNow("Message");
}

const rowClass =
  "flex min-h-14 w-full items-center gap-3.5 rounded-card px-4 py-2 text-start";
const pickable = clsx(
  "cursor-pointer transition-colors duration-120 ease-standard motion-reduce:transition-none",
  "hover:bg-text/5 active:bg-text/10",
  "aria-[pressed=true]:bg-accent-start/12 aria-[checked=true]:bg-accent-start/12",
);

function LineBody({ line }: { line: EvidenceLine }) {
  return (
    <span className="flex min-w-0 flex-1 flex-col gap-[3px]">
      <span className="text-body text-text">{lineText(line)}</span>
      <span className="truncate text-micro text-text-2">
        {[line.sender ? `@${line.sender}` : "Deleted account"]
          .concat(line.reported ? ["Reported"] : [])
          .join(" · ")}
      </span>
    </span>
  );
}

export function HeldMessages({
  lines,
  selected,
  onToggle,
}: {
  lines: EvidenceLine[];
  /** Set when lines can be picked (an open conversation report). */
  selected?: ReadonlySet<string>;
  onToggle?: (id: string) => void;
}) {
  return (
    <ol data-testid="held-messages" className="mt-2 flex flex-col gap-1 px-0">
      {lines.map((line) => (
        <li key={line.id}>
          {onToggle && selected ? (
            <Pressable
              type="button"
              aria-pressed={selected.has(line.id)}
              onClick={() => onToggle(line.id)}
              className={clsx(rowClass, pickable)}
            >
              <MessageSquare
                size={24}
                strokeWidth={1.5}
                aria-hidden
                className="shrink-0 text-text"
              />
              <LineBody line={line} />
              <Check
                size={20}
                aria-hidden
                className={clsx(
                  "shrink-0 text-accent-text",
                  selected.has(line.id) ? "opacity-100" : "opacity-0",
                )}
              />
            </Pressable>
          ) : (
            <div
              className={clsx(rowClass, line.reported && "bg-accent-start/12")}
            >
              <MessageSquare
                size={24}
                strokeWidth={1.5}
                aria-hidden
                className="shrink-0 text-text"
              />
              <LineBody line={line} />
            </div>
          )}
        </li>
      ))}
    </ol>
  );
}

/** The members a conversation report's held lines name, in first-seen order. */
export function heldSenders(lines: EvidenceLine[]): string[] {
  const seen: string[] = [];
  for (const l of lines) {
    if (l.sender && !seen.includes(l.sender)) seen.push(l.sender);
  }
  return seen;
}

export function MemberPicker({
  members,
  picked,
  onPick,
}: {
  members: string[];
  picked: string | null;
  onPick: (username: string) => void;
}) {
  const t = useT();
  return (
    <div
      role="radiogroup"
      aria-label={t("Member to act on")}
      data-testid="member-picker"
      className="mt-2 flex flex-col gap-1"
    >
      {members.map((username) => (
        <Pressable
          key={username}
          type="button"
          role="radio"
          aria-checked={picked === username}
          onClick={() => onPick(username)}
          className={clsx(rowClass, pickable)}
        >
          <User
            size={24}
            strokeWidth={1.5}
            aria-hidden
            className="shrink-0 text-text"
          />
          <span className="min-w-0 flex-1 truncate text-body text-text">
            @{username}
          </span>
          <Check
            size={20}
            aria-hidden
            className={clsx(
              "shrink-0 text-accent-text",
              picked === username ? "opacity-100" : "opacity-0",
            )}
          />
        </Pressable>
      ))}
    </div>
  );
}
