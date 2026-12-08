"use client";

// Message actions — Figma Message Actions (own and received): a centred
// "Message" card with Reply, Copy and Report (or Delete for Everyone on your
// own message), and the eight quick reactions above the message, which stays
// bright over the scrim. Report hands the message to the Report dialog (SF1).
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import { Flag, Link2, MessageSquare, X } from "lucide-react";
import type { ChatEntry } from "@/controllers/use-conversation";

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

const ROW =
  "flex h-12 w-full items-center gap-3 px-4 text-left text-body transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none";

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
  const entry = target?.entry;
  const anchor = target?.anchor;

  const close = onClose;

  const mine = entry?.mine ?? false;
  const viewportW = typeof window === "undefined" ? 1440 : window.innerWidth;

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
                aria-label="Reactions"
                style={{
                  top: Math.max(8, anchor.top - 56),
                  ...(mine
                    ? { right: Math.max(8, viewportW - anchor.right) }
                    : { left: Math.max(8, anchor.left) }),
                }}
                className="fixed flex items-center gap-1 rounded-pill bg-bg-elev px-2 py-1 shadow-lg"
              >
                {QUICK_REACTIONS.map((emoji) => (
                  <button
                    key={emoji}
                    type="button"
                    aria-label={`React ${emoji}`}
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
                  </button>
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
                      ? "rounded-[20px] rounded-br-[4px] bg-accent text-on-accent"
                      : "rounded-[20px] rounded-bl-[4px] bg-border text-text",
                  )}
                >
                  <span className="block max-w-[232px] whitespace-pre-wrap break-words">
                    {entry.message.body}
                  </span>
                </div>
              ) : null}
            </>
          ) : null}
          <div className="fixed left-[calc(50%+var(--rail-half))] top-1/2 w-[min(340px,calc(100vw-32px))] -translate-x-1/2 -translate-y-1/2 overflow-hidden rounded-[24px] bg-bg-elev py-2 shadow-lg">
            <RadixDialog.Title className="px-4 pb-1 pt-2 text-center font-display text-body-lg font-bold text-text">
              Message
            </RadixDialog.Title>
            {entry ? (
              <>
                <button
                  type="button"
                  className={clsx(ROW, "text-text")}
                  onClick={() => {
                    onReply(entry);
                    close();
                  }}
                >
                  <MessageSquare size={20} aria-hidden />
                  Reply
                </button>
                <button
                  type="button"
                  className={clsx(ROW, "text-text")}
                  onClick={() => {
                    onCopy(entry);
                    close();
                  }}
                >
                  <Link2 size={20} aria-hidden />
                  Copy
                </button>
                {mine ? (
                  <button
                    type="button"
                    className={clsx(ROW, "text-error")}
                    onClick={() => {
                      onDelete(entry);
                      close();
                    }}
                  >
                    <X size={20} aria-hidden />
                    Delete for Everyone
                  </button>
                ) : (
                  <button
                    type="button"
                    className={clsx(ROW, "text-error")}
                    onClick={() => {
                      onReport(entry);
                      close();
                    }}
                  >
                    <Flag size={20} aria-hidden />
                    Report
                  </button>
                )}
              </>
            ) : null}
          </div>
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}
