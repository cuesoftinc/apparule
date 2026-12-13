"use client";

// Story viewers (D-1 ST3, Figma "Story Viewers"): "Viewers" with the count,
// Viewer Rows newest first (name, "Viewed Nh ago", a heart for a reaction, a
// Replied tag that opens Messages), then "Delete This Story" (confirm, then
// the story and its views go at once). Loading, empty and error states.
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { Pressable } from "@/components/ui/Pressable";
import { useState } from "react";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import Link from "next/link";
import { Avatar } from "@/components/ui/Avatar";
import { CircleAlert, Eye, Heart, X } from "@/components/icons";
import { formatAgoPhrase } from "@/lib/format";
import { useStoryViewers } from "@/controllers/use-story-viewer";
import { Button } from "@/components/ui/Button";
import { Skeleton } from "@/components/ui/Skeleton";
import { useT } from "@/i18n/I18nProvider";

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
    <RadixDialog.Root
      open={open}
      onOpenChange={(next) => {
        onOpenChange(next);
        if (!next) setConfirming(false);
      }}
    >
      <RadixDialog.Portal>
        <RadixDialog.Overlay className="fixed inset-0 z-[41] bg-black/50" />
        <RadixDialog.Content
          aria-describedby={undefined}
          data-testid="story-viewers"
          className={clsx(
            "fixed z-[42] flex max-h-[85vh] w-full flex-col overflow-hidden bg-bg-elev text-text outline-none",
            "inset-x-0 bottom-0 rounded-t-card",
            "md:inset-x-auto md:bottom-auto md:start-[calc(50%+var(--rail-half))] md:top-1/2 md:w-[540px] md:-translate-x-1/2 md:rtl:translate-x-1/2 md:-translate-y-1/2 md:rounded-card",
          )}
        >
          <RadixDialog.Close
            aria-label={t("Close")}
            className="absolute end-2 top-2 grid size-9 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
          >
            <X size={20} aria-hidden />
          </RadixDialog.Close>
          <RadixDialog.Title className="px-4 pb-1 pt-4 text-center font-display text-body-lg font-bold">
            {t("Viewers")}
          </RadixDialog.Title>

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
            <div
              role="alert"
              className="flex flex-col items-center gap-2 px-8 pb-8 pt-6 text-center"
            >
              <span className="mb-1 grid size-[60px] place-items-center rounded-pill bg-raised text-error">
                <CircleAlert size={24} aria-hidden />
              </span>
              <h3 className="font-display text-body-lg font-bold">
                {t("Couldn't load viewers")}
              </h3>
              <p className="text-body text-text-2">
                {t("Check your connection and try again.")}
              </p>
              <Button size="sm" className="mt-2" onClick={retry}>
                {t("Try Again")}
              </Button>
            </div>
          ) : data.items.length === 0 ? (
            <div className="flex flex-col items-center gap-2 px-8 pb-8 pt-6 text-center">
              <span className="mb-1 grid size-[60px] place-items-center rounded-pill bg-accent-tint text-accent">
                <Eye size={24} aria-hidden />
              </span>
              <h3 className="font-display text-body-lg font-bold">
                {t("No viewers yet")}
              </h3>
              <p className="max-w-64 text-body text-text-2">
                {t("People who watch your story show up here.")}
              </p>
            </div>
          ) : (
            <>
              <p className="px-4 pb-1 text-micro text-text-2">
                {t("Seen by")} {data.seen_count} · {data.reaction_count}{" "}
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
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}
