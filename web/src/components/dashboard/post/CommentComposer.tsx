"use client";

// CommentComposer — Figma "Reactions Row" and "Composer": eight quick
// reactions (they add to the draft), a "Replying to" line, then the avatar,
// a 44 px pill field and Send. Signed-out viewers get no composer.
import { Pressable } from "@/components/ui/Pressable";
import { type FormEvent, type RefObject } from "react";
import { Send, User, X } from "lucide-react";
import { Avatar } from "@/components/ui/Avatar";
import {
  COMMENT_MAX,
  type CommentAuthorSeed,
} from "@/controllers/use-reel-comments";
import { useT } from "@/i18n/I18nProvider";

export const QUICK_REACTIONS = ["❤️", "😂", "😮", "😍", "👏", "🔥", "😢", "🙌"];

export interface CommentComposerProps {
  me: CommentAuthorSeed | null;
  draft: string;
  onDraftChange: (draft: string) => void;
  replyingTo: string | null;
  onCancelReply: () => void;
  sendFailed: boolean;
  onSubmit: () => void;
  inputRef: RefObject<HTMLInputElement | null>;
  showReactions?: boolean;
}

export function CommentComposer({
  me,
  draft,
  onDraftChange,
  replyingTo,
  onCancelReply,
  sendFailed,
  onSubmit,
  inputRef,
  showReactions = true,
}: CommentComposerProps) {
  const t = useT();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    onSubmit();
  };
  const react = (emoji: string) => {
    onDraftChange((draft + emoji).slice(0, COMMENT_MAX));
    inputRef.current?.focus();
  };
  return (
    <div className="shrink-0 bg-bg-elev">
      {showReactions ? (
        <div
          role="group"
          aria-label={t("Quick reactions")}
          className="flex h-[52px] items-center justify-between px-5"
        >
          {QUICK_REACTIONS.map((emoji) => (
            <Pressable
              key={emoji}
              type="button"
              aria-label={t("React {emoji}", { emoji: emoji })}
              onClick={() => react(emoji)}
              className="grid size-11 cursor-pointer place-items-center rounded-pill font-display text-[20px] font-medium transition-[transform,background-color] duration-120 ease-standard hover:bg-hover active:scale-90 active:bg-pressed motion-reduce:transition-none motion-reduce:active:scale-100"
            >
              {emoji}
            </Pressable>
          ))}
        </div>
      ) : null}
      {replyingTo ? (
        <div className="flex items-center justify-between px-4 pb-1 text-caption text-text-2">
          <span>
            {t("Replying to @")}
            {replyingTo}
          </span>
          <Pressable
            type="button"
            aria-label={t("Cancel reply")}
            onClick={onCancelReply}
            className="grid size-8 cursor-pointer place-items-center rounded-pill hover:bg-hover active:bg-pressed"
          >
            <X size={16} />
          </Pressable>
        </div>
      ) : null}
      {sendFailed ? (
        <p role="alert" className="px-4 pb-1 text-caption text-error">
          {t("Couldn’t post your comment. Try again.")}
        </p>
      ) : null}
      <form
        onSubmit={submit}
        className="flex h-16 items-center gap-2 ps-4 pe-2"
      >
        {me?.avatar_url ? (
          <Avatar size={32} name={me.username} src={me.avatar_url} />
        ) : (
          <span className="grid size-8 shrink-0 place-items-center rounded-pill border border-border bg-raised text-text-2">
            <User size={16} aria-hidden />
          </span>
        )}
        <input
          ref={inputRef}
          type="text"
          value={draft}
          maxLength={COMMENT_MAX}
          onChange={(e) => onDraftChange(e.target.value)}
          placeholder={t("Add a comment…")}
          aria-label={t("Add a comment")}
          className="h-11 min-w-0 flex-1 rounded-[22px] border border-border bg-transparent px-4 text-body text-text placeholder:text-text-2 focus-visible:border-accent-start focus-visible:outline-none"
        />
        <Pressable
          type="submit"
          aria-label={t("Post comment")}
          disabled={!draft.trim()}
          className="grid size-11 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-[transform,background-color] duration-120 ease-standard enabled:hover:bg-hover enabled:active:scale-90 enabled:active:bg-pressed disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none motion-reduce:enabled:active:scale-100"
        >
          <Send size={24} />
        </Pressable>
      </form>
    </div>
  );
}
