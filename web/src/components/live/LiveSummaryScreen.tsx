"use client";

// Go Live · Summary (LV5, pages.md D-4): who went live and for how long, the
// viewer, comment and heart totals, the replay's progress, and Post as Reel
// or Discard.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import clsx from "clsx";
import { CircleAlert } from "@/components/icons";
import Image from "next/image";
import Link from "next/link";
import { useToasts } from "@/components/dashboard/toast-context";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { Avatar } from "@/components/ui/Avatar";
import { Button } from "@/components/ui/Button";
import { ConfirmDialog } from "@/components/ui/ConfirmDialog";
import { useState } from "react";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { useLiveSummary } from "@/controllers/use-live";
import { formatCount } from "@/lib/format";
import type { LiveStream, LiveSummary } from "@/models/entities/live";
import { liveDuration } from "./live-format";
import { LiveColumn } from "./live-parts";
import { HighlightsPanel } from "./LiveScale";
import { N_ } from "@/i18n/marker";
import { useT } from "@/i18n/I18nProvider";

const HOME = "/dashboard";

function Stat({ label, value }: { label: string; value: string }) {
  return (
    <div className="px-3">
      <dt className="text-micro text-text-2">{label}</dt>
      <dd className="tnum mt-1 font-display text-title font-medium text-text">
        {value}
      </dd>
    </div>
  );
}

const REPLAY_LINE: Record<LiveSummary["replay"]["state"], string> = {
  none: N_("No recording for this live"),
  processing: N_("Processing the video"),
  ready: N_("Ready to post"),
  published: N_("Posted to your Reels"),
};

function SummarySkeleton() {
  return (
    <div aria-hidden data-testid="summary-skeleton" className="mt-4">
      <div className="flex items-center gap-3">
        <Skeleton kind="avatar" />
        <div className="flex flex-col gap-2">
          <SkeletonBlock className="h-2.5 w-[110px] rounded-pill" />
          <SkeletonBlock className="h-2 w-[180px] rounded-pill" />
        </div>
      </div>
      <div className="mt-8 grid grid-cols-3 gap-y-8">
        {Array.from({ length: 6 }, (_, i) => (
          <div key={i} className="px-3">
            <SkeletonBlock className="h-2 w-[56px] rounded-pill" />
            <SkeletonBlock className="mt-3 h-4 w-[48px] rounded-pill" />
          </div>
        ))}
      </div>
      <Skeleton kind="media" className="mt-8 h-[72px] rounded-card" />
    </div>
  );
}

function Loaded({
  summary,
  stream,
  posting,
  postFailed,
  onPost,
  editing,
  onHidden,
  onDelete,
}: {
  summary: LiveSummary;
  stream: LiveStream | null;
  posting: boolean;
  postFailed: boolean;
  onPost: () => void;
  editing: boolean;
  onHidden: (hidden: boolean) => void;
  onDelete: () => void;
}) {
  const t = useT();
  const [confirmDelete, setConfirmDelete] = useState(false);
  const hidden = summary.replay.hidden === true;
  const cut = summary.status === "cut";
  const busy = summary.replay.state === "processing";
  return (
    <>
      {cut ? (
        <p role="alert" className="mt-4 text-body text-error">
          {t("Your live was stopped because it broke our rules.")}
        </p>
      ) : null}
      {stream ? (
        <div className="mt-5 flex items-center gap-3 px-1">
          <Avatar
            size={44}
            name={stream.host.display_name}
            src={stream.host.avatar_url}
          />
          <div className="min-w-0">
            <p className="truncate font-display text-body font-bold text-text">
              {stream.host.display_name}
            </p>
            <p className="truncate text-caption text-text-2">
              {stream.title} · {formatCount(summary.unique_viewers)}{" "}
              {t("viewers")}
            </p>
          </div>
        </div>
      ) : null}
      <dl className="mt-8 grid grid-cols-3 gap-y-8" data-testid="summary-stats">
        <Stat
          label={t("Viewers")}
          value={formatCount(summary.unique_viewers)}
        />
        <Stat
          label={t("Peak Watching")}
          value={formatCount(summary.peak_viewers)}
        />
        <Stat label={t("Time Live")} value={liveDuration(summary.duration_s)} />
        <Stat
          label={t("Comments")}
          value={formatCount(summary.comment_count)}
        />
        <Stat label={t("Hearts")} value={formatCount(summary.heart_count)} />
        <Stat
          label={t("New Followers")}
          value={formatCount(summary.new_followers)}
        />
      </dl>
      <div
        className="mt-8 flex items-center gap-3 px-3"
        data-testid="summary-replay"
      >
        <span className="relative h-[72px] w-14 shrink-0 overflow-hidden rounded-card bg-raised">
          {stream?.cover_url ? (
            <Image
              src={stream.cover_url}
              alt=""
              fill
              sizes="56px"
              className="object-cover"
            />
          ) : null}
        </span>
        <div className="min-w-0 flex-1">
          <p className="font-display text-body font-bold text-text">
            {t("Your Replay")}
          </p>
          <p className="text-caption text-text-2">
            {postFailed
              ? t("Couldn't post the replay")
              : hidden
                ? t("Hidden from viewers")
                : REPLAY_LINE[summary.replay.state]}
          </p>
          {busy ? (
            <div
              role="progressbar"
              aria-label={t("Processing the video")}
              className="mt-2 h-1 overflow-hidden rounded-pill bg-raised"
            >
              <div className="h-full w-1/4 animate-pulse rounded-pill bg-accent motion-reduce:animate-none" />
            </div>
          ) : null}
        </div>
        {postFailed ? (
          <CircleAlert size={22} className="shrink-0 text-error" aria-hidden />
        ) : null}
      </div>
      {summary.replay.state === "published" ? (
        <div
          className="mt-4 flex gap-3 px-3"
          data-testid="summary-replay-actions"
        >
          <Button
            kind="secondary"
            loading={editing}
            onClick={() => onHidden(!hidden)}
          >
            {hidden ? t("Show Replay") : t("Hide Replay")}
          </Button>
          <Button
            kind="secondary"
            disabled={editing}
            onClick={() => setConfirmDelete(true)}
          >
            {t("Delete Replay")}
          </Button>
        </div>
      ) : null}
      <ConfirmDialog
        open={confirmDelete}
        onOpenChange={setConfirmDelete}
        title={t("Delete this replay?")}
        body={t(
          "Viewers can no longer watch it. Your recording stays, so you can post it again.",
        )}
        confirmLabel={t("Delete Replay")}
        destructive
        onConfirm={async () => {
          setConfirmDelete(false);
          onDelete();
        }}
      />
      <div className="mt-8">
        {stream ? <HighlightsPanel id={stream.id} /> : null}
      </div>
      <div className="mt-10 flex flex-col gap-3">
        {!cut &&
        summary.replay.state !== "published" &&
        summary.replay.state !== "none" ? (
          <Button loading={posting} onClick={onPost}>
            {postFailed ? t("Try Again") : t("Post as Reel")}
          </Button>
        ) : null}
        <Link
          href={HOME}
          className={clsx(
            "inline-flex h-12 cursor-pointer items-center justify-center rounded-card bg-raised text-body font-bold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
          )}
        >
          {t("Discard")}
        </Link>
      </div>
    </>
  );
}

export function LiveSummaryScreen({ id }: { id: string }) {
  const t = useT();
  const {
    state,
    reload,
    post,
    posting,
    postFailed,
    editing,
    setHidden,
    remove,
  } = useLiveSummary(id);
  const { showToast } = useToasts();
  return (
    <LiveColumn testId="live-summary" state={state.status}>
      <PageHeader
        title={t("Live Ended")}
        back={{ href: HOME, label: t("Back to Home") }}
      />
      {state.status === "loading" ? (
        <>
          <SummarySkeleton />
          <div className="mt-10 flex flex-col gap-3">
            <ButtonGroup fill>
              <Button kind="secondary" disabled>
                {t("Post as Reel")}
              </Button>
              <Button kind="secondary" disabled>
                {t("Discard")}
              </Button>
            </ButtonGroup>
          </div>
        </>
      ) : null}
      {state.status === "error" || state.status === "denied" ? (
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind={state.status === "error" && state.offline ? "offline" : "error"}
          className="my-auto"
          title={t("Couldn't load your summary")}
          body={t("Check your connection and try again.")}
          actionLabel={t("Try Again")}
          onAction={reload}
        />
      ) : null}
      {state.status === "ready" ? (
        <Loaded
          summary={state.data.summary}
          stream={state.data.stream}
          posting={posting}
          postFailed={postFailed}
          editing={editing}
          onHidden={(hidden) =>
            void setHidden(hidden).then((ok) =>
              showToast(
                ok
                  ? {
                      kind: "success",
                      message: hidden
                        ? N_("Replay hidden")
                        : N_("Replay shown"),
                    }
                  : {
                      kind: "error",
                      message: N_("Couldn't change the replay"),
                    },
              ),
            )
          }
          onDelete={() =>
            void remove().then((ok) =>
              showToast(
                ok
                  ? { kind: "success", message: N_("Replay deleted") }
                  : {
                      kind: "error",
                      message: N_("Couldn't delete the replay"),
                    },
              ),
            )
          }
          onPost={() =>
            void post().then(
              (ok) =>
                ok &&
                showToast({
                  kind: "success",
                  message: N_("Posting your replay"),
                }),
            )
          }
        />
      ) : null}
    </LiveColumn>
  );
}
