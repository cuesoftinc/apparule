"use client";

// Chat Composer — Figma 278:2037: a 48 px pill field with the image control
// (accent tint) and the "Message" input; the send control appears once there
// is text. A locked chat swaps the input for its reason ("You’re no longer in
// this group"). A reply in progress shows above the field.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Camera, Send, X } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { MAX_MESSAGE_PHOTOS } from "@/models";
import { useT } from "@/i18n/I18nProvider";

const PHOTO_TYPES = ["image/jpeg", "image/png", "image/webp"];
const PHOTO_MAX_BYTES = 10 * 1024 * 1024;

export interface ComposerProps {
  /** Text and the photos chosen with it; either may be empty, not both. */
  onSend: (text: string, photos: File[]) => void;
  /** A chosen file the chat cannot send, with the reason. */
  onPhotoRejected?: (reason: string) => void;
  /** The chat is closed: the field is drawn disabled with this line. */
  lockedReason?: string;
  replyingTo?: { name: string; preview: string } | null;
  onCancelReply?: () => void;
  autoFocus?: boolean;
  /** The field's accessible name; "Message" when not given. */
  label?: string;
  /** Called on each keystroke in the field (the typing frame, throttled by the caller). */
  onTyping?: () => void;
}

export function Composer({
  onSend,
  onPhotoRejected,
  lockedReason,
  replyingTo,
  onCancelReply,
  autoFocus = false,
  label,
  onTyping,
}: ComposerProps) {
  const t = useT();
  const [text, setText] = useState("");
  const [photos, setPhotos] = useState<{ file: File; url: string }[]>([]);
  const picker = useRef<HTMLInputElement | null>(null);
  const locked = lockedReason !== undefined;
  const ready = (text.trim().length > 0 || photos.length > 0) && !locked;

  useEffect(
    () => () => photos.forEach((p) => p.url && URL.revokeObjectURL(p.url)),
    // The previews are released when the composer goes; each removal frees its own.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [],
  );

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

  const submit = () => {
    if (!ready) return;
    onSend(
      text,
      photos.map((p) => p.file),
    );
    // The chat now owns the files and their previews.
    setText("");
    setPhotos([]);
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
              {t("Replying to")} {replyingTo.name}
            </span>
            <span className="block truncate text-micro text-text-2">
              {replyingTo.preview}
            </span>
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
      {photos.length > 0 ? (
        <ul
          data-testid="staged-photos"
          aria-label={t("Photos to send")}
          className="mb-2 flex gap-2 overflow-x-auto"
        >
          {photos.map((p, i) => (
            <li key={`${p.file.name}-${i}`} className="relative shrink-0">
              {/* eslint-disable-next-line @next/next/no-img-element -- a local preview */}
              <img
                src={p.url}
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
      <input
        ref={picker}
        type="file"
        multiple
        accept={PHOTO_TYPES.join(",")}
        aria-label={t("Choose photos")}
        hidden
        onChange={(e) => choose(e.target.files)}
      />
      <form
        onSubmit={(e) => {
          e.preventDefault();
          submit();
        }}
        className={clsx(
          "flex h-12 items-center gap-1.5 rounded-pill border border-border bg-bg ps-1.5 pe-1 backdrop-blur-[12px]",
          "focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-accent",
          locked && "opacity-70",
        )}
      >
        <Pressable
          type="button"
          aria-label={t("Add a photo")}
          onClick={() => picker.current?.click()}
          disabled={locked}
          className="grid size-11 shrink-0 place-items-center rounded-pill bg-accent-tint text-accent transition-colors duration-120 ease-standard enabled:hover:bg-hover enabled:active:bg-pressed disabled:cursor-not-allowed motion-reduce:transition-none"
        >
          <Camera size={20} aria-hidden />
        </Pressable>
        <input
          type="text"
          value={text}
          onChange={(e) => {
            setText(e.target.value);
            if (e.target.value) onTyping?.();
          }}
          disabled={locked}
          maxLength={1000}
          autoFocus={autoFocus}
          aria-label={label ?? t("Message")}
          placeholder={lockedReason ?? t("Message")}
          className="min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2 disabled:cursor-not-allowed"
        />
        {ready ? (
          <Pressable
            type="submit"
            aria-label={t("Send")}
            className="grid size-10 shrink-0 place-items-center rounded-pill bg-accent text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-90 motion-reduce:active:scale-100 motion-reduce:transition-none"
          >
            <Send size={18} aria-hidden />
          </Pressable>
        ) : null}
      </form>
    </div>
  );
}
