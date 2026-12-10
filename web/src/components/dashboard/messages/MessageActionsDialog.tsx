"use client";

// Message actions — Figma Message Actions (own and received): a centred
// "Message" card with Reply, Copy and Report (or Delete for Everyone on your
// own message), and the eight quick reactions beside the message, which stays
// bright over the scrim: above it, or below it when that row would cover
// another message (reactionBarTop). Report hands the message to the Report
// dialog (SF1).
import { Pressable } from "@/components/ui/Pressable";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import { Copy, Flag, MessageSquare, X } from "lucide-react";
import type { ChatEntry } from "@/controllers/use-conversation";
import { useT } from "@/i18n/I18nProvider";

export const QUICK_REACTIONS = ["❤️", "😂", "😮", "😍", "👏", "🔥", "😢", "🙌"];

export interface MessageActionsDialogProps {
  target: { entry: ChatEntry; anchor: DOMRect } | null;
  reaction?: string;
  onClose: () => void;
  onReply: (entry: ChatEntry) => void;
  onCopy: (entry: ChatEntry) => void;
  onDelete: (entry: ChatEntry) => void;
  onReact: (entry: ChatEntry, emoji: string) => void;
  onReport: (entry: ChatEntry) => void;
}

/** The reaction bar: eight 36 px buttons, 4 px apart, 8 px in and 4 down. */
export const REACTION_BAR = { width: 8 * 36 + 7 * 4 + 16, height: 44, gap: 12 };

interface Rect {
  left: number;
  right: number;
  top: number;
  bottom: number;
}

const overlap = (a: Rect, b: Rect) =>
  Math.max(0, Math.min(a.right, b.right) - Math.max(a.left, b.left)) *
  Math.max(0, Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top));

/**
 * Where the reaction bar's top goes: 12 px above the message, else 12 px
 * below it when the row above would cover another message, else whichever
 * of the two covers less; never off the top of the window.
 */
export function reactionBarTop(
  anchor: Rect,
  barLeft: number,
  others: Rect[],
  viewportH: number,
): number {
  const { width, height, gap } = REACTION_BAR;
  const at = (top: number): Rect => ({
    left: barLeft,
    right: barLeft + width,
    top,
    bottom: top + height,
  });
  const above = Math.max(8, anchor.top - gap - height);
  const below = Math.min(viewportH - 8 - height, anchor.bottom + gap);
  const cover = (top: number) =>
    others.reduce((sum, o) => sum + overlap(at(top), o), 0) +
    overlap(at(top), anchor);
  const up = cover(above);
  if (up === 0) return above;
  const down = cover(below);
  return down < up ? below : above;
}

/** The other messages on screen, read when the actions open. */
function otherMessages(anchor: Rect): Rect[] {
  if (typeof document === "undefined") return [];
  return [...document.querySelectorAll('[data-testid="message"] > div')]
    .map((el) => el.getBoundingClientRect())
    .filter(
      (r) =>
        r.width > 0 &&
        !(
          Math.abs(r.top - anchor.top) < 1 && Math.abs(r.left - anchor.left) < 1
        ),
    );
}

const ROW =
  "flex h-12 w-full items-center gap-3 px-4 text-start text-body transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none";

export function MessageActionsDialog({
  target,
  reaction,
  onClose,
  onReply,
  onCopy,
  onDelete,
  onReact,
  onReport,
}: MessageActionsDialogProps) {
  const t = useT();
  const entry = target?.entry;
  const anchor = target?.anchor;

  const close = onClose;

  const mine = entry?.mine ?? false;
  const viewportW = typeof window === "undefined" ? 1440 : window.innerWidth;
  const viewportH = typeof window === "undefined" ? 900 : window.innerHeight;
  const barLeft = anchor
    ? mine
      ? viewportW - Math.max(8, viewportW - anchor.right) - REACTION_BAR.width
      : Math.max(8, anchor.left)
    : 0;
  const barTop = anchor
    ? reactionBarTop(anchor, barLeft, otherMessages(anchor), viewportH)
    : 0;

  return (
    <RadixDialog.Root
      open={target !== null}
      onOpenChange={(o) => !o && close()}
    >
      <RadixDialog.Portal>
        <RadixDialog.Overlay className="fixed inset-0 z-40 bg-scrim/50 motion-reduce:animate-none" />
        <RadixDialog.Content
          aria-describedby={undefined}
          data-testid="message-actions"
          className="fixed inset-0 z-40 outline-none"
          onClick={(e) => {
            if (e.target === e.currentTarget) close();
          }}
        >
          {entry && anchor ? (
            <>
              <div
                role="group"
                aria-label={t("Reactions")}
                style={{
                  top: barTop,
                  ...(mine
                    ? { right: Math.max(8, viewportW - anchor.right) }
                    : { left: Math.max(8, anchor.left) }),
                }}
                className="fixed flex items-center gap-1 rounded-pill bg-bg-elev px-2 py-1 shadow-lg"
              >
                {QUICK_REACTIONS.map((emoji) => (
                  <Pressable
                    key={emoji}
                    type="button"
                    aria-label={t("React {emoji}", { emoji: emoji })}
                    aria-pressed={reaction === emoji}
                    onClick={() => {
                      onReact(entry, emoji);
                      close();
                    }}
                    className={clsx(
                      "grid size-9 place-items-center rounded-pill text-[20px] transition-transform duration-120 ease-standard hover:scale-110 hover:bg-hover active:scale-95 motion-reduce:transition-none motion-reduce:hover:scale-100",
                      reaction === emoji && "bg-accent-tint",
                    )}
                  >
                    <span aria-hidden="true">{emoji}</span>
                  </Pressable>
                ))}
              </div>
              {entry.message.kind === "text" && entry.message.body ? (
                <div
                  aria-hidden="true"
                  style={{
                    top: anchor.top,
                    ...(mine
                      ? { right: Math.max(8, viewportW - anchor.right) }
                      : { left: Math.max(8, anchor.left) }),
                  }}
                  className={clsx(
                    "pointer-events-none fixed max-w-[260px] px-3.5 py-2.5 text-body",
                    mine
                      ? "rounded-[20px] rounded-ee-[4px] bg-accent text-on-accent"
                      : "rounded-[20px] rounded-es-[4px] bg-border text-text",
                  )}
                >
                  <span className="block max-w-[232px] whitespace-pre-wrap break-words">
                    {entry.message.body}
                  </span>
                </div>
              ) : null}
            </>
          ) : null}
          <div className="fixed start-[calc(50%+var(--rail-half))] top-1/2 w-[min(340px,calc(100vw-32px))] -translate-x-1/2 -translate-y-1/2 overflow-hidden rounded-[24px] bg-bg-elev py-2 shadow-lg">
            <RadixDialog.Title className="px-4 pb-1 pt-2 text-center font-display text-body-lg font-bold text-text">
              {t("Message")}
            </RadixDialog.Title>
            {entry ? (
              <>
                <Pressable
                  type="button"
                  className={clsx(ROW, "text-text")}
                  onClick={() => {
                    onReply(entry);
                    close();
                  }}
                >
                  <MessageSquare size={20} aria-hidden />

                  {t("Reply")}
                </Pressable>
                <Pressable
                  type="button"
                  className={clsx(ROW, "text-text")}
                  onClick={() => {
                    onCopy(entry);
                    close();
                  }}
                >
                  <Copy size={20} aria-hidden />

                  {t("Copy")}
                </Pressable>
                {mine ? (
                  <Pressable
                    type="button"
                    className={clsx(ROW, "text-error")}
                    onClick={() => {
                      onDelete(entry);
                      close();
                    }}
                  >
                    <X size={20} aria-hidden />

                    {t("Delete for Everyone")}
                  </Pressable>
                ) : (
                  <Pressable
                    type="button"
                    className={clsx(ROW, "text-error")}
                    onClick={() => {
                      onReport(entry);
                      close();
                    }}
                  >
                    <Flag size={20} aria-hidden />

                    {t("Report")}
                  </Pressable>
                )}
              </>
            ) : null}
          </div>
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}
