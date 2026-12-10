"use client";

// Edit screen of the story creator (Figma "Story Creator · Edit" and its
// Loading and Error frames): the picture in a 9:16 card on the immersive
// ground (full screen on a phone) with close, the text, look and effects tools,
// the text overlay, the tagged look, the audience chip and the Post button.
import { Pressable } from "@/components/ui/Pressable";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import {
  ChevronRight,
  MoreHorizontal,
  Shirt,
  Sparkles,
  Type,
  X,
} from "lucide-react";
import { useEffect, useRef, useState, type ReactNode } from "react";
import type { CapturedMedia } from "@/controllers/use-creator-camera";
import { formatMoney } from "@/lib/format";
import { Skeleton } from "@/components/ui/Skeleton";
import { CreatorState } from "./CreatorState";
import { STORY_TEXT_MAX } from "@/lib/creator-limits";
import type { OwnLook } from "@/controllers/use-own-looks";
import { useT } from "@/i18n/I18nProvider";

export type Audience = "followers" | "everyone";

function Tool({
  icon: Icon,
  label,
  disabled,
  pressed,
  onClick,
}: {
  icon: typeof Type;
  label: string;
  disabled?: boolean;
  pressed?: boolean;
  onClick?: () => void;
}) {
  return (
    <Pressable
      type="button"
      aria-label={label}
      aria-pressed={pressed}
      disabled={disabled}
      onClick={onClick}
      className={clsx(
        "grid size-12 place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard motion-reduce:transition-none",
        "enabled:cursor-pointer enabled:hover:bg-media-pill enabled:active:bg-scrim/70",
        "disabled:cursor-not-allowed disabled:opacity-40",
        pressed && "bg-media-pill",
      )}
    >
      <Icon
        size={22}
        strokeWidth={1.8}
        aria-hidden
        className="drop-shadow-[0_1px_2px_rgba(14,18,32,0.55)]"
      />
    </Pressable>
  );
}

function Frame({
  children,
  onClose,
}: {
  children: ReactNode;
  onClose: () => void;
}) {
  const t = useT();
  return (
    <RadixDialog.Root
      open
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
    >
      <RadixDialog.Portal>
        <RadixDialog.Content
          aria-describedby={undefined}
          data-testid="creator-edit"
          className="fixed inset-0 z-40 flex items-center justify-center bg-immersive text-on-media outline-none"
        >
          <RadixDialog.Title className="sr-only">
            {t("Story Creator")}
          </RadixDialog.Title>
          {children}
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}

const CARD =
  "relative isolate overflow-hidden bg-immersive-card max-md:fixed max-md:inset-0 md:h-[calc(100dvh-80px)] md:aspect-[9/16] md:rounded-[24px]";

export function StoryEditScreen({
  media,
  text,
  onText,
  look,
  onTagLook,
  audience,
  onAudience,
  canEveryone,
  failed,
  onClose,
  onRetry,
  onPost,
}: {
  media: CapturedMedia;
  text: string;
  onText: (text: string) => void;
  look: OwnLook | null;
  /** Null for an account with no looks to tag. */
  onTagLook: (() => void) | null;
  audience: Audience;
  onAudience: (audience: Audience) => void;
  /** Designers who are 18 or over may post to everyone. */
  canEveryone: boolean;
  /** The picture or clip could not be read. */
  failed: boolean;
  onClose: () => void;
  onRetry: () => void;
  onPost: () => void;
}) {
  const t = useT();
  const [loaded, setLoaded] = useState(false);
  const [broken, setBroken] = useState(false);
  const [typing, setTyping] = useState(false);
  const input = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (typing) input.current?.focus();
  }, [typing]);

  if (failed || broken) {
    const video = media.kind === "video";
    return (
      <Frame onClose={onClose}>
        <Pressable
          type="button"
          aria-label={t("Close")}
          onClick={onClose}
          className="absolute start-3 top-3 z-20 grid size-11 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-media-pill active:bg-scrim/70 motion-reduce:transition-none md:start-[calc(50%-231px+8px)]"
        >
          <X size={22} strokeWidth={1.8} aria-hidden />
        </Pressable>
        <div className="w-[calc(100vw-32px)] overflow-hidden rounded-[20px] bg-bg-elev md:w-[398px]">
          <CreatorState
            kind="error"
            state="edit-error"
            title={
              video
                ? t("Couldn’t read this video")
                : t("Couldn’t open this photo")
            }
            body={
              video
                ? t("Pick another video or try again.")
                : t("Pick another photo or try again.")
            }
            actionLabel={t("Try Again")}
            onAction={onRetry}
            primary
            className="py-[54px]"
          />
        </div>
      </Frame>
    );
  }

  const shown = loaded;
  return (
    <Frame onClose={onClose}>
      <div
        className={CARD}
        data-testid="story-card"
        data-loaded={shown || undefined}
      >
        {media.kind === "video" ? (
          <video
            src={media.previewUrl}
            muted
            loop
            autoPlay
            playsInline
            aria-label={t("Preview of your story")}
            onLoadedData={() => setLoaded(true)}
            onError={() => setBroken(true)}
            className="absolute inset-0 size-full object-cover"
          />
        ) : (
          // eslint-disable-next-line @next/next/no-img-element -- a local blob URL
          <img
            src={media.previewUrl}
            alt={t("Preview of your story")}
            onLoad={() => setLoaded(true)}
            onError={() => setBroken(true)}
            className="absolute inset-0 size-full object-cover"
          />
        )}
        {!shown ? (
          <div
            aria-busy="true"
            data-testid="story-edit-loading"
            className="absolute inset-0 z-30 bg-border"
          >
            <Skeleton kind="media" className="h-full! rounded-none" />
          </div>
        ) : null}
        <div
          aria-hidden
          className="absolute inset-x-0 top-0 h-[140px] bg-gradient-to-b from-immersive-card to-transparent"
        />
        <div
          aria-hidden
          className="absolute inset-x-0 bottom-0 h-[320px] bg-gradient-to-t from-immersive-card via-immersive-card/90 to-transparent"
        />

        <Pressable
          type="button"
          aria-label={t("Close")}
          onClick={onClose}
          className={clsx(
            "absolute start-2 top-3 z-40 grid size-11 cursor-pointer place-items-center rounded-pill transition-colors duration-120 ease-standard motion-reduce:transition-none",
            shown
              ? "bg-immersive text-on-media hover:bg-scrim active:bg-scrim"
              : "text-text hover:bg-hover active:bg-pressed",
          )}
        >
          <X size={22} strokeWidth={1.8} aria-hidden />
        </Pressable>

        {shown ? (
          <>
            <div className="absolute end-3 top-[18px] z-20 flex flex-col gap-7">
              <Tool
                icon={Type}
                label={t("Add text")}
                pressed={typing}
                onClick={() => setTyping((on) => !on)}
              />
              {onTagLook ? (
                <Tool
                  icon={Shirt}
                  label={t("Tag a look")}
                  onClick={onTagLook}
                />
              ) : null}
              <Tool icon={Sparkles} label={t("Effects")} disabled />
              <Tool icon={MoreHorizontal} label={t("More")} disabled />
            </div>

            <div className="absolute inset-x-4 bottom-[100px] z-20 flex flex-col items-start gap-3">
              {typing ? (
                <div className="flex w-full flex-col gap-1">
                  <label htmlFor="story-text" className="sr-only">
                    {t("Text on your story")}
                  </label>
                  <input
                    id="story-text"
                    ref={input}
                    value={text}
                    maxLength={STORY_TEXT_MAX}
                    onChange={(event) => onText(event.target.value)}
                    onBlur={() => setTyping(false)}
                    onKeyDown={(event) => {
                      if (event.key === "Enter") setTyping(false);
                      if (event.key === "Escape") {
                        event.stopPropagation();
                        setTyping(false);
                      }
                    }}
                    placeholder={t("Add text")}
                    className="h-11 w-full border-0 border-b border-on-media-soft bg-transparent text-body-lg font-semibold text-on-media outline-none placeholder:text-on-media-soft focus:border-b-2 focus:border-on-media"
                  />
                  <span className="tnum self-end text-micro text-on-media-soft">
                    {text.length}/{STORY_TEXT_MAX}
                  </span>
                </div>
              ) : text ? (
                <p
                  data-testid="story-text"
                  className="text-body-lg font-semibold text-on-media md:text-body"
                >
                  {text}
                </p>
              ) : null}
              {look ? (
                <Pressable
                  type="button"
                  onClick={onTagLook ?? undefined}
                  aria-label={t("Tagged look: {title}", { title: look.title })}
                  className="flex h-11 max-w-full cursor-pointer items-center gap-2 rounded-pill border border-on-media-soft bg-media-pill px-3 text-body font-semibold text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/60 active:bg-scrim motion-reduce:transition-none"
                >
                  <Shirt size={18} aria-hidden />
                  <span className="truncate">
                    {look.title}
                    {look.priceMinor !== null
                      ? ` · ${formatMoney(look.priceMinor, look.currency)}`
                      : ""}
                  </span>
                  <ChevronRight size={16} aria-hidden />
                </Pressable>
              ) : null}
              <div className="flex w-full items-center justify-between">
                {canEveryone ? (
                  <Pressable
                    type="button"
                    aria-label={t("Audience: {audience}. Press to change.", {
                      audience:
                        audience === "followers"
                          ? t("Followers")
                          : t("Everyone"),
                    })}
                    data-testid="story-audience"
                    onClick={() =>
                      onAudience(
                        audience === "followers" ? "everyone" : "followers",
                      )
                    }
                    className="inline-flex h-8 cursor-pointer items-center rounded-pill bg-accent px-3 text-micro font-semibold text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100 motion-reduce:transition-none"
                  >
                    {audience === "followers" ? t("Followers") : t("Everyone")}
                  </Pressable>
                ) : (
                  <span
                    data-testid="story-audience"
                    className="inline-flex h-8 items-center rounded-pill bg-accent px-3 text-micro font-semibold text-on-accent"
                  >
                    {t("Followers")}
                  </span>
                )}
                <Pressable
                  type="button"
                  aria-label={t("Post story")}
                  data-testid="story-post"
                  onClick={onPost}
                  className="grid size-11 cursor-pointer place-items-center rounded-pill bg-on-media text-immersive transition-transform duration-120 ease-standard hover:bg-on-media-soft active:scale-95 motion-reduce:transition-none motion-reduce:active:scale-100"
                >
                  <ChevronRight size={22} strokeWidth={2} aria-hidden />
                </Pressable>
              </div>
            </div>
          </>
        ) : null}
      </div>
    </Frame>
  );
}
