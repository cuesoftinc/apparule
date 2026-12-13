"use client";

// Go Live · Broadcast (LV4, pages.md D-4): the host's room: LIVE badge and
// viewer count over the camera, the chat, and the control bar (flip, mute,
// camera, End). Ending asks first, then opens the summary.
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import {
  Mic,
  MicOff,
  Radio,
  RefreshCw,
  Video,
  VideoOff,
} from "@/components/icons";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { AdsHeader } from "@/components/ads/AdsHeader";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { useCameraPreview } from "@/controllers/use-camera";
import { useBroadcast } from "@/controllers/use-live";
import { useHostModeration, useHostRunway } from "@/controllers/use-live-scale";
import { useLineupLooks, useOwnLooks } from "@/controllers/use-live";
import { CameraNotice } from "./CameraNotice";
import { LiveColumn, ViewerCount } from "./live-parts";
import { LiveBadge } from "@/components/ui/StoryRing";
import { RunwayControls, RunwayNote } from "./LiveScale";
import {
  RunningOrderSheet,
  entryOfPost,
  type OrderEntry,
} from "./RunningOrderSheet";
import {
  CameraVideo,
  REACTIONS,
  RoomBanner,
  RoomCard,
  RoomComments,
  RoomDialog,
  RoomMedia,
} from "./LiveRoom";
import { publisherOf, releasePublisher } from "@/lib/whip";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

function EndedRedirect({ to }: { to: string }) {
  const router = useRouter();
  useEffect(() => router.replace(to), [router, to]);
  return null;
}

const CONTROL =
  "grid size-9 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none";

export function BroadcastScreen({ id }: { id: string }) {
  const t = useT();
  const router = useRouter();
  const { state, end, retry } = useBroadcast(id);
  const camera = useCameraPreview();
  // The Go Live page's WebRTC session carries this room's camera from here on.
  const media = camera.media;
  useEffect(() => {
    if (media) void publisherOf(id)?.replaceStream(media);
  }, [id, media]);
  const ended = state.phase === "ended";
  useEffect(() => {
    if (ended) void releasePublisher(id);
  }, [id, ended]);
  const [confirming, setConfirming] = useState(false);
  const [ending, setEnding] = useState(false);
  const [endFailed, setEndFailed] = useState(false);
  const stream = state.stream;
  const runway = useHostRunway(
    id,
    stream?.started_at ?? null,
    state.phase === "live",
  );
  const moderation = useHostModeration(id, runway.notify);
  const own = useOwnLooks(stream?.host.username ?? null);
  const [ordering, setOrdering] = useState(false);
  const order: OrderEntry[] = runway.looks.map((look) => ({
    postId: look.post_id,
    caption: look.caption,
    coverUrl: look.cover_url,
  }));
  const lineup = useLineupLooks(stream?.event_id);
  const ownLooks = own.state.status === "ready" ? own.state.data : [];
  const candidates = [
    ...ownLooks,
    ...lineup.filter((l) => !ownLooks.some((p) => p.id === l.id)),
  ].map(entryOfPost);
  const visibleComments = state.comments.filter(
    (c) => !moderation.hidden.has(c.id) && !moderation.muted.has(c.author.id),
  );

  const summary = `/dashboard/live/go/${id}/summary`;

  if (state.phase === "unavailable") {
    return (
      <LiveColumn testId="broadcast-denied" state="denied">
        <AdsHeader
          title={t("Go Live")}
          backHref="/dashboard/live"
          backLabel={t("Back to runways")}
        />
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="denied"
          icon={Radio}
          className="my-auto"
          title={t("Live is for designers and organisers")}
          body={t(
            "Designer and organiser accounts aged 18 and over can go live. You can still watch and comment.",
          )}
          actionLabel={t("Browse Runways")}
          actionHref="/dashboard/live"
        />
      </LiveColumn>
    );
  }

  if (state.phase === "ended") return <EndedRedirect to={summary} />;

  return (
    <RoomDialog label={t("Your live")} onClose={() => setConfirming(true)}>
      <RoomCard loading={state.phase === "loading" || !stream}>
        {state.phase === "loading" || !stream ? (
          <div data-testid="broadcast-connecting" aria-busy="true">
            <div
              className="absolute inset-x-4 top-4 flex items-center gap-2"
              aria-hidden
            >
              <SkeletonBlock onMedia className="h-6 w-[52px] rounded-pill" />
              <SkeletonBlock onMedia className="h-6 w-[52px] rounded-pill" />
            </div>
            {state.phase === "error" ? (
              <div className="absolute inset-x-4 top-[88px] flex flex-col gap-3">
                <RoomBanner>{t("Couldn’t reach your live")}</RoomBanner>
                <Button
                  kind="secondary"
                  size="sm"
                  onClick={retry}
                  className="self-start"
                >
                  {t("Try Again")}
                </Button>
              </div>
            ) : (
              <RoomBanner>{t("Connecting to the live…")}</RoomBanner>
            )}
          </div>
        ) : (
          <>
            <RoomMedia poster={stream.cover_url}>
              <CameraVideo
                stream={camera.media}
                className={clsx(
                  "absolute inset-0 size-full object-cover",
                  (camera.status !== "on" || camera.cameraOff) && "hidden",
                  camera.facing === "user" && "-scale-x-100",
                )}
              />
            </RoomMedia>
            <CameraNotice
              status={camera.status}
              onRequest={camera.request}
              className="absolute inset-x-4 top-[140px] z-20 flex flex-col items-start gap-2 rounded-xl bg-immersive-card/95 p-3 me-14"
            />
            <div className="absolute inset-x-4 top-4 z-20 flex items-center gap-3 md:top-[27px]">
              <LiveBadge />
              <ViewerCount count={stream.viewers} plain className="px-0" />
            </div>
            {state.reconnecting ? (
              <RoomBanner>
                {tNow("Reconnecting… your connection is weak")}
              </RoomBanner>
            ) : (
              <RunwayNote runway={runway} />
            )}
            <ul
              aria-label={t("Reactions")}
              className="absolute end-4 top-[168px] z-20 flex flex-col gap-2"
            >
              {REACTIONS.map((r) => (
                <li
                  key={r.kind}
                  className="grid size-9 place-items-center text-body-lg"
                >
                  <span aria-hidden>{r.glyph}</span>
                  <span className="sr-only">
                    {r.kind} {stream.reactions?.[r.kind] ?? 0}
                  </span>
                </li>
              ))}
            </ul>
            {visibleComments.length === 0 ? (
              <p
                data-testid="broadcast-empty"
                className="absolute inset-x-4 bottom-[100px] z-10 text-caption text-on-media"
              >
                {t(
                  "Comments from viewers appear here. Share your live to get people watching.",
                )}
              </p>
            ) : (
              <RoomComments
                comments={visibleComments}
                hostUsername={stream.host.username}
                onHide={(c) => void moderation.hide(c.id)}
                onMute={(c) => void moderation.mute(c.author.id)}
                className="bottom-[96px]"
              />
            )}
            <div
              role="toolbar"
              aria-label={t("Broadcast controls")}
              className="absolute inset-x-4 bottom-6 z-20 flex items-center gap-3 md:inset-x-8 md:gap-7"
            >
              <Pressable
                type="button"
                aria-label={t("Flip camera")}
                onClick={camera.flip}
                className={CONTROL}
              >
                <RefreshCw size={22} aria-hidden />
              </Pressable>
              <Pressable
                type="button"
                aria-label={
                  camera.muted ? t("Unmute microphone") : t("Mute microphone")
                }
                aria-pressed={camera.muted}
                onClick={camera.toggleMute}
                className={CONTROL}
              >
                {camera.muted ? (
                  <MicOff size={22} aria-hidden />
                ) : (
                  <Mic size={22} aria-hidden />
                )}
              </Pressable>
              <Pressable
                type="button"
                aria-label={
                  camera.cameraOff ? t("Turn camera on") : t("Turn camera off")
                }
                aria-pressed={camera.cameraOff}
                onClick={camera.toggleCamera}
                className={CONTROL}
              >
                {camera.cameraOff ? (
                  <VideoOff size={22} aria-hidden />
                ) : (
                  <Video size={22} aria-hidden />
                )}
              </Pressable>
              <RunwayControls
                runway={runway}
                onOpenOrder={
                  candidates.length > 0 || order.length > 0
                    ? () => setOrdering(true)
                    : undefined
                }
              />
              <span className="flex-1" />
              <Pressable
                type="button"
                onClick={() => setConfirming(true)}
                className="h-[42px] w-[85px] cursor-pointer rounded-xl border border-on-media-soft bg-immersive text-body font-bold text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
              >
                {t("End")}
              </Pressable>
            </div>
          </>
        )}
      </RoomCard>
      {ordering ? (
        <RunningOrderSheet
          open
          onOpenChange={setOrdering}
          initial={order}
          candidates={candidates}
          onSave={runway.setOrder}
        />
      ) : null}
      <Sheet
        open={confirming}
        onOpenChange={setConfirming}
        title={t("End Your Live?")}
        centered
      >
        <p className="text-body text-text-2">
          {t(
            "Your live stops for everyone watching. You can post the recording as a Reel afterwards.",
          )}
        </p>
        {endFailed ? (
          <p role="alert" className="mt-2 text-caption text-error">
            {t("Couldn’t end your live. Try again.")}
          </p>
        ) : null}
        <div className="mt-4 flex flex-col gap-2">
          <ButtonGroup fill>
            <Button
              kind="destructive"
              loading={ending}
              onClick={async () => {
                setEnding(true);
                setEndFailed(false);
                try {
                  await end();
                  router.push(summary);
                } catch {
                  setEndFailed(true);
                } finally {
                  setEnding(false);
                }
              }}
            >
              {t("End Live")}
            </Button>
            <Button kind="secondary" onClick={() => setConfirming(false)}>
              {t("Keep Going")}
            </Button>
          </ButtonGroup>
        </div>
      </Sheet>
    </RoomDialog>
  );
}
