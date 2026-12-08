"use client";

// Chat Composer — Figma 278:2037: a 48 px pill field with the image control
// (accent tint) and the "Message" input; the send control appears once there
// is text. A locked chat swaps the input for its reason ("You’re no longer in
// this group"). A reply in progress shows above the field.
import clsx from "clsx";
import { Camera, Send, X } from "lucide-react";
import { useState } from "react";

export interface ComposerProps {
  onSend: (text: string) => void;
  onPhoto: () => void;
  /** The chat is closed: the field is drawn disabled with this line. */
  lockedReason?: string;
  replyingTo?: { name: string; preview: string } | null;
  onCancelReply?: () => void;
  autoFocus?: boolean;
}

export function Composer({
  onSend,
  onPhoto,
  lockedReason,
  replyingTo,
  onCancelReply,
  autoFocus = false,
}: ComposerProps) {
  const [text, setText] = useState("");
  const locked = lockedReason !== undefined;
  const ready = text.trim().length > 0 && !locked;

  const submit = () => {
    if (!ready) return;
    onSend(text);
    setText("");
  };

  return (
    <div className="shrink-0 px-3 py-2">
      {replyingTo ? (
        <div
          data-testid="reply-chip"
          className="mb-2 flex items-center gap-2 rounded-card bg-raised px-3 py-2"
        >
          <span className="min-w-0 flex-1">
            <span className="block text-micro font-semibold text-text">
              Replying to {replyingTo.name}
            </span>
            <span className="block truncate text-micro text-text-2">
              {replyingTo.preview}
            </span>
          </span>
          <button
            type="button"
            aria-label="Cancel reply"
            onClick={onCancelReply}
            className="grid size-8 shrink-0 place-items-center rounded-pill text-text-2 hover:bg-hover active:bg-pressed"
          >
            <X size={16} aria-hidden />
          </button>
        </div>
      ) : null}
      <form
        onSubmit={(e) => {
          e.preventDefault();
          submit();
        }}
        className={clsx(
          "flex h-12 items-center gap-1.5 rounded-pill border border-border bg-bg pl-1.5 pr-1 backdrop-blur-[12px]",
          "focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-accent",
          locked && "opacity-70",
        )}
      >
        <button
          type="button"
          aria-label="Add a photo"
          onClick={onPhoto}
          disabled={locked}
          className="grid size-11 shrink-0 place-items-center rounded-pill bg-accent-tint text-accent transition-colors duration-120 ease-standard enabled:hover:bg-hover enabled:active:bg-pressed disabled:cursor-not-allowed motion-reduce:transition-none"
        >
          <Camera size={20} aria-hidden />
        </button>
        <input
          type="text"
          value={text}
          onChange={(e) => setText(e.target.value)}
          disabled={locked}
          maxLength={1000}
          autoFocus={autoFocus}
          aria-label="Message"
          placeholder={lockedReason ?? "Message"}
          className="min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2 disabled:cursor-not-allowed"
        />
        {ready ? (
          <button
            type="submit"
            aria-label="Send"
            className="grid size-10 shrink-0 place-items-center rounded-pill bg-accent text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-90 motion-reduce:active:scale-100 motion-reduce:transition-none"
          >
            <Send size={18} aria-hidden />
          </button>
        ) : null}
      </form>
    </div>
  );
}
