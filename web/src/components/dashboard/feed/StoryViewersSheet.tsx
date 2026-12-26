"use client";

// Story viewers (D-1 ST3, Figma "Story Viewers"): "Viewers" with the count,
// Viewer Rows newest first (name, "Viewed Nh ago", a heart for a reaction, a
// Replied tag that opens Messages), then "Delete This Story" (confirm, then
// the story and its views go at once). Loading, empty and error states.
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { Pressable } from "@/components/ui/Pressable";
import { useState } from "react";
import Link from "next/link";
import { Avatar } from "@/components/ui/Avatar";
import { Eye, Heart, X } from "@/components/icons";
import { formatAgoPhrase } from "@/lib/format";
import { useStoryViewers } from "@/controllers/use-story-viewer";
import { Button } from "@/components/ui/Button";
import { Skeleton } from "@/components/ui/Skeleton";
import { useT } from "@/i18n/I18nProvider";
import { Sheet } from "@/components/ui/Sheet";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";

export function StoryViewersSheet({
  open,
  onOpenChange,
  state,
  onDelete,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  state: ReturnType<typeof useStoryViewers>;
  onDelete: () => Promise<void>;
}) {
  const t = useT();
  const [confirming, setConfirming] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const { data, status, retry } = state;

  return (
    <Sheet
      open={open}
      onOpenChange={(next) => {
        onOpenChange(next);
        if (!next) setConfirming(false);
      }}
      title={t("Viewers")}
      raised
      bare
      testId="story-viewers"
    >
      {confirming ? (
        <div className="flex flex-col gap-4 p-4">
          <p className="text-body text-text-2">
            {t("Delete this story? It and its views go at once.")}
          </p>
          <ButtonGroup fill>
            <Button
              kind="destructive"
              loading={deleting}
              onClick={() => {
                setDeleting(true);
                void onDelete().finally(() => setDeleting(false));
              }}
            >
              {t("Delete")}
            </Button>
            <Button kind="secondary" onClick={() => setConfirming(false)}>
              {t("Cancel")}
            </Button>
          </ButtonGroup>
        </div>
      ) : status === "loading" ? (
        <ul aria-busy="true" className="flex flex-col px-4 pb-4 pt-2">
          {Array.from({ length: 4 }, (_, i) => (
            <li key={i} className="flex h-16 items-center gap-3">
              <Skeleton kind="avatar" className="size-10" />
              <div className="flex flex-1 flex-col gap-1.5">
                <Skeleton kind="line" className="h-2.5 w-28 rounded-pill" />
                <Skeleton kind="line" className="h-2.5 w-20 rounded-pill" />
              </div>
            </li>
          ))}
        </ul>
      ) : status === "error" || !data ? (
        <ErrorState title={t("Couldn't load viewers")} onRetry={retry} />
      ) : data.items.length === 0 ? (
        <EmptyState
          context="profile"
          icon={Eye}
          title={t("No viewers yet")}
          line={t("People who watch your story show up here.")}
        />
      ) : (
        <>
          <p className="px-4 pb-1 text-micro text-text-2">
            {t("Seen by")} {data.seen_count} · {data.reaction_label}{" "}
            {t("reactions")}
          </p>
          <ul className="overflow-y-auto px-4">
            {data.items.map((v) => (
              <li
                key={v.account.username}
                className="flex h-[72px] items-center gap-3 border-b border-border"
              >
                <Avatar
                  size={40}
                  name={v.account.display_name}
                  src={v.account.avatar_url}
                />
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="truncate text-body font-semibold">
                    {v.account.display_name}
                  </span>
                  <span className="text-micro text-text-2">
                    {t("Viewed")} {formatAgoPhrase(v.viewed_at)}
                  </span>
                </span>
                {v.replied ? (
                  <Link
                    href="/dashboard/messages"
                    prefetch={false}
                    className="rounded-pill bg-accent-tint px-2.5 py-1 text-micro font-semibold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover motion-reduce:transition-none"
                  >
                    {t("Replied")}
                  </Link>
                ) : null}
                {v.reaction ? (
                  <Heart
                    size={18}
                    className="text-accent"
                    aria-label={t("Reacted with a heart")}
                  />
                ) : null}
              </li>
            ))}
          </ul>
        </>
      )}

      {!confirming && status !== "error" ? (
        <Pressable
          type="button"
          onClick={() => setConfirming(true)}
          className="flex h-14 w-full cursor-pointer items-center gap-3 px-6 text-body text-error transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          <X size={18} aria-hidden />

          {t("Delete This Story")}
        </Pressable>
      ) : null}
    </Sheet>
  );
}
