"use client";

// StoryTray — Figma "Story Tray" (276:975): the ring row above the feed.
// Default (rings), Loading (skeleton rings), Empty (only Your Story plus a
// hint); an error hides the tray (D-0 FD1). Items open the story viewer.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { adKey, type StoryTrayItem } from "@/models";
import type { ReactNode } from "react";
import { Skeleton } from "@/components/ui/Skeleton";
import { StoryRing, type StoryRingKind } from "@/components/ui/StoryRing";
import { useT } from "@/i18n/I18nProvider";

function kindOf(item: StoryTrayItem): StoryRingKind {
  if (item.own) return "own-add";
  if (item.has_live) return "live";
  return item.unseen ? "unseen" : "seen";
}

export function StoryTray({
  viewer,
  items,
  loading,
  error,
  onOpen,
  onOpenOwn,
}: {
  viewer: { display_name: string; avatar_url: string | null };
  items: StoryTrayItem[];
  loading: boolean;
  error: boolean;
  onOpen: (item: StoryTrayItem) => void;
  /** Own ring: opens the viewer when a story exists, else the creator. */
  onOpenOwn: (hasStory: boolean) => void;
}) {
  const t = useT();
  if (error) return null;
  if (loading) {
    return (
      <div
        aria-busy="true"
        data-testid="story-tray-loading"
        className="flex items-start gap-4 overflow-hidden px-card pb-0.5 pt-1 lg:px-0"
      >
        {Array.from({ length: 5 }, (_, i) => (
          <div
            key={i}
            className="flex h-[94px] w-[72px] shrink-0 flex-col items-center gap-1.5"
          >
            <Skeleton kind="avatar" className="size-[72px]" />
            <span className="flex h-4 items-center">
              <Skeleton kind="line" className="h-2! w-11! rounded-pill" />
            </span>
          </div>
        ))}
      </div>
    );
  }
  const ownItem = items.find((i) => i.own);
  const others = items.filter((i) => !i.own);
  // Live rings lead (api.md §2.6), then the viewer's own ring, then the rest.
  const lead = others.filter((i) => i.has_live);
  const rest = others.filter((i) => !i.has_live);
  const cell = (key: string, node: ReactNode) => (
    <li key={key} className="shrink-0">
      {node}
    </li>
  );
  const itemButton = (item: StoryTrayItem) => {
    const kind = kindOf(item);
    const label = item.account.display_name;
    const sponsored = item.sponsored !== undefined;
    return (
      <Pressable
        type="button"
        onClick={() => onOpen(item)}
        data-kind={kind}
        data-sponsored={sponsored ? "" : undefined}
        aria-label={sponsored ? `${label}, ${t("Sponsored")}` : undefined}
        className={BUTTON}
      >
        <StoryRing
          kind={kind}
          size={72}
          name={label}
          src={item.account.avatar_url}
        />
        <span
          className={clsx(
            "w-full truncate text-center text-micro",
            item.unseen || item.has_live ? "text-text" : "text-text-2",
          )}
        >
          {sponsored ? t("Sponsored") : label}
        </span>
        {item.unseen && !sponsored ? (
          <span className="sr-only">{t("new story")}</span>
        ) : null}
      </Pressable>
    );
  };
  const keyOf = (i: StoryTrayItem) =>
    i.sponsored ? adKey(i.sponsored.serve_id) : i.account.username;
  return (
    <section aria-label={t("Stories")} className="px-card pb-0.5 pt-1 lg:px-0">
      <ul className="flex items-start gap-4 overflow-x-auto">
        {lead.map((i) => cell(keyOf(i), itemButton(i)))}
        {cell(
          "own",
          <Pressable
            type="button"
            onClick={() => onOpenOwn(ownItem !== undefined)}
            data-kind={ownItem ? "own" : "own-add"}
            aria-label={ownItem ? t("Your story") : t("Add to your story")}
            className={BUTTON}
          >
            <StoryRing
              kind="own-add"
              size={72}
              name={viewer.display_name}
              src={ownItem?.account.avatar_url ?? viewer.avatar_url}
            />
            <span className="w-full truncate text-center text-micro text-text">
              {t("Your Story")}
            </span>
          </Pressable>,
        )}
        {rest.map((i) => cell(keyOf(i), itemButton(i)))}
        {others.every((i) => i.sponsored) ? (
          <li className="self-start pt-5 text-micro text-text-2">
            {t("Stories from designers you follow show up here")}
          </li>
        ) : null}
      </ul>
    </section>
  );
}

const BUTTON =
  "flex w-[72px] cursor-pointer flex-col items-center gap-1.5 rounded-card transition-opacity duration-120 ease-standard hover:opacity-80 active:opacity-60 motion-reduce:transition-none";
