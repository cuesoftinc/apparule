"use client";

// Composer — the one message field, on FloatingBar (Instagram's large grey
// pill, glass over media), for chats, comments and text over media. The field grows to --ap-layout-composer-max-
// lines; the send control appears with text; Enter sends, Shift+Enter breaks
// the line. A locked composer shows its reason and takes nothing.
//   chat     a solid camera disc (staged photos go with the text) beside the field
//   comment  `leading` (the viewer's avatar) beside the field, Post as a word,
//            optional quick reactions in a row above
//   media    the dark glass over a photograph or video
// `placement` docks it: inline in the flow, sticky above the foot of its
// scroller, fixed at the screen's foot or absolute in its positioned parent.
import {
  useEffect,
  useImperativeHandle,
  useRef,
  useState,
  type FormEvent,
  type KeyboardEvent,
  type ReactNode,
  type Ref,
  type RefObject,
} from "react";
import clsx from "clsx";
import { Camera, Send, X } from "@/components/icons";
import { blobSrc } from "@/lib/blob-url";
import { MAX_MESSAGE_PHOTOS } from "@/models";
import { useT } from "@/i18n/I18nProvider";
import {
  FloatingBar,
  FloatingBarDock,
  type FloatingBarPlacement,
} from "./FloatingBar";
import { IconButton } from "./IconButton";
import { BareTextarea, FileInput, MediaTextarea } from "./Input";
import { Pressable } from "./Pressable";

export const QUICK_REACTIONS = ["❤️", "😂", "😮", "😍", "👏", "🔥", "😢", "🙌"];

export type ComposerVariant = "chat" | "comment" | "media";

const PHOTO_TYPES = ["image/jpeg", "image/png", "image/webp"];
const PHOTO_MAX_BYTES = 10 * 1024 * 1024;

export interface ComposerProps {
  variant?: ComposerVariant;
  /** Text and the photos chosen with it; either may be empty, not both. */
  onSend: (text: string, photos: File[]) => void;
  /** Controlled text; the composer keeps its own when not given. */
  value?: string;
  onValueChange?: (value: string) => void;
  /** The field's accessible name; "Message" when not given. */
  label?: string;
  placeholder?: string;
  /** The send control's name; "Send" when not given. */
  sendLabel?: string;
  maxLength?: number;
  /** The composer is closed: the field is drawn disabled with this line. */
  lockedReason?: string;
  replyingTo?: { name: string; preview?: string } | null;
  onCancelReply?: () => void;
  /** A send that failed, shown above the field. */
  error?: string;
  /** Stage photos with the text; on for chat. */
  photos?: boolean;
  /** A chosen file the chat cannot send, with the reason. */
  onPhotoRejected?: (reason: string) => void;
  /** Beside the field, in place of the photo control. */
  leading?: ReactNode;
  /** Quick reactions: each adds to the draft. */
  reactions?: readonly string[];
  autoFocus?: boolean;
  /** Called on each keystroke (the typing frame, throttled by the caller). */
  onTyping?: () => void;
  inputRef?: RefObject<HTMLTextAreaElement | null>;
  placement?: FloatingBarPlacement;
  scrollRef?: RefObject<HTMLElement | null>;
  className?: string;
  "data-testid"?: string;
}

export function Composer({
  variant = "chat",
  onSend,
  value,
  onValueChange,
  label,
  placeholder,
  sendLabel,
  maxLength,
  lockedReason,
  replyingTo,
  onCancelReply,
  error,
  photos: photosOn = variant === "chat",
  onPhotoRejected,
  leading,
  reactions,
  autoFocus = false,
  onTyping,
  inputRef,
  placement = "inline",
  scrollRef,
  className,
  "data-testid": testId,
}: ComposerProps) {
  const t = useT();
  const [own, setOwn] = useState("");
  const text = value ?? own;
  const [photos, setPhotos] = useState<{ file: File; url: string }[]>([]);
  const picker = useRef<HTMLInputElement | null>(null);
  const field = useRef<HTMLTextAreaElement | null>(null);
  useImperativeHandle(
    inputRef as Ref<HTMLTextAreaElement | null> | undefined,
    () => field.current as HTMLTextAreaElement,
  );
  const locked = lockedReason !== undefined;
  const ready = (text.trim().length > 0 || photos.length > 0) && !locked;
  const media = variant === "media";
  const Field = media ? MediaTextarea : BareTextarea;

  useEffect(
    () => () => photos.forEach((p) => p.url && URL.revokeObjectURL(p.url)),
    // The previews are released when the composer goes; each removal frees its own.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [],
  );

  // The field grows with its text; the CSS caps it at the token's line count.
  useEffect(() => {
    const el = field.current;
    if (!el) return;
    el.style.height = "auto";
    if (el.scrollHeight > 0) el.style.height = `${el.scrollHeight}px`;
  }, [text]);

  const setText = (next: string) => {
    onValueChange?.(next);
    if (value === undefined) setOwn(next);
  };

  const choose = (files: FileList | null) => {
    if (!files) return;
    const next = [...photos];
    for (const file of Array.from(files)) {
      if (!PHOTO_TYPES.includes(file.type)) {
        onPhotoRejected?.("Photos must be JPEG, PNG or WebP.");
        continue;
      }
      if (file.size > PHOTO_MAX_BYTES) {
        onPhotoRejected?.("Photos must be 10 MB or smaller.");
        continue;
      }
      if (next.length >= MAX_MESSAGE_PHOTOS) {
        onPhotoRejected?.(
          `You can send up to ${MAX_MESSAGE_PHOTOS} photos in one message.`,
        );
        break;
      }
      next.push({
        file,
        url:
          typeof URL.createObjectURL === "function"
            ? URL.createObjectURL(file)
            : "",
      });
    }
    setPhotos(next);
    if (picker.current) picker.current.value = "";
  };

  const removePhoto = (index: number) => {
    const gone = photos[index];
    if (gone?.url) URL.revokeObjectURL(gone.url);
    setPhotos(photos.filter((_, i) => i !== index));
  };

  const submit = (e?: FormEvent) => {
    e?.preventDefault();
    if (!ready) return;
    onSend(
      text,
      photos.map((p) => p.file),
    );
    // The chat now owns the files and their previews.
    if (value === undefined) setOwn("");
    setPhotos([]);
  };

  const onKeyDown = (e: KeyboardEvent<HTMLTextAreaElement>) => {
    if (e.key !== "Enter" || e.shiftKey || e.nativeEvent.isComposing) return;
    e.preventDefault();
    submit();
  };

  const react = (emoji: string) => {
    setText((text + emoji).slice(0, maxLength));
    field.current?.focus();
  };

  const name = label ?? t("Message");
  return (
    <FloatingBarDock
      placement={placement}
      scrollRef={scrollRef}
      className={className}
    >
      <div className="flex w-full flex-col gap-2">
        {reactions && reactions.length > 0 ? (
          <FloatingBar
            media={media}
            role="group"
            aria-label={t("Quick reactions")}
            className="flex items-center justify-between px-3"
          >
            {reactions.map((emoji) => (
              <IconButton
                size="md"
                key={emoji}
                type="button"
                aria-label={t("React {emoji}", { emoji: emoji })}
                onClick={() => react(emoji)}
                disabled={locked}
                className="font-display text-title font-medium"
              >
                {emoji}
              </IconButton>
            ))}
          </FloatingBar>
        ) : null}
        <FloatingBar
          as="form"
          media={media}
          onSubmit={submit}
          data-testid={testId ?? "composer"}
          data-variant={variant}
          data-locked={locked ? "" : undefined}
          className={clsx(
            !media && "ap-glass-field",
            "flex w-full flex-col gap-2 rounded-3xl p-1.5",
            "focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-accent",
            locked && "opacity-70",
          )}
        >
          {replyingTo ? (
            <div
              data-testid="reply-chip"
              className="mx-1 mt-1 flex items-center gap-2 rounded-card bg-raised px-3 py-2"
            >
              <span className="min-w-0 flex-1">
                <span className="block text-micro font-semibold text-text">
                  {t("Replying to")} {replyingTo.name}
                </span>
                {replyingTo.preview ? (
                  <span className="block truncate text-micro text-text-2">
                    {replyingTo.preview}
                  </span>
                ) : null}
              </span>
              <Pressable
                type="button"
                aria-label={t("Cancel reply")}
                onClick={onCancelReply}
                className="grid size-8 shrink-0 place-items-center rounded-pill text-text-2 hover:bg-hover active:bg-pressed"
              >
                <X size={16} aria-hidden />
              </Pressable>
            </div>
          ) : null}
          {error ? (
            <p role="alert" className="px-3 pt-1 text-caption text-error">
              {error}
            </p>
          ) : null}
          {photos.length > 0 ? (
            <ul
              data-testid="staged-photos"
              aria-label={t("Photos to send")}
              className="mx-1 mt-1 flex gap-2 overflow-x-auto"
            >
              {photos.map((p, i) => (
                <li key={`${p.file.name}-${i}`} className="relative shrink-0">
                  {/* eslint-disable-next-line @next/next/no-img-element -- a local preview */}
                  <img
                    src={blobSrc(p.url)}
                    alt={t("Photo {number} to send", { number: i + 1 })}
                    className="size-16 rounded-card bg-raised object-cover"
                  />
                  <Pressable
                    type="button"
                    aria-label={t("Remove photo {number}", { number: i + 1 })}
                    onClick={() => removePhoto(i)}
                    className="absolute -end-1.5 -top-1.5 grid size-6 place-items-center rounded-pill border border-border bg-bg text-text-2 hover:bg-hover active:bg-pressed"
                  >
                    <X size={14} aria-hidden />
                  </Pressable>
                </li>
              ))}
            </ul>
          ) : null}
          {photosOn ? (
            <FileInput
              ref={picker}
              multiple
              accept={PHOTO_TYPES.join(",")}
              aria-label={t("Choose photos")}
              hidden
              onChange={(e) => choose(e.target.files)}
            />
          ) : null}
          <div className="flex items-end gap-1.5">
            {photosOn ? (
              <IconButton
                size="md"
                type="button"
                aria-label={t("Add a photo")}
                onClick={() => picker.current?.click()}
                disabled={locked}
                tone={media ? "media" : "filled"}
                className="shrink-0"
              >
                <Camera size={20} aria-hidden />
              </IconButton>
            ) : null}
            {leading ? (
              <span className="grid size-11 shrink-0 place-items-center">
                {leading}
              </span>
            ) : null}
            <Field
              ref={(el) => {
                field.current = el;
              }}
              rows={1}
              value={text}
              onChange={(e) => {
                setText(e.target.value);
                if (e.target.value) onTyping?.();
              }}
              onKeyDown={onKeyDown}
              disabled={locked}
              maxLength={maxLength}
              autoFocus={autoFocus}
              aria-label={name}
              placeholder={
                lockedReason ??
                placeholder ??
                (variant === "chat" ? `${name}…` : name)
              }
              className="ap-composer-field min-w-0 flex-1 bg-transparent px-2"
            />
            {ready && variant === "comment" ? (
              <Pressable
                type="submit"
                aria-label={sendLabel ?? t("Send")}
                className="grid h-9 shrink-0 cursor-pointer place-items-center rounded-pill px-3 text-body font-semibold text-accent-text hover:bg-hover active:bg-pressed"
              >
                {t("Post")}
              </Pressable>
            ) : ready ? (
              <IconButton
                size="md"
                type="submit"
                aria-label={sendLabel ?? t("Send")}
                tone="filled"
                className="shrink-0"
              >
                <Send size={18} aria-hidden />
              </IconButton>
            ) : null}
          </div>
        </FloatingBar>
      </div>
    </FloatingBarDock>
  );
}
