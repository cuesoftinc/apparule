"use client";

// Go Live · Broadcast (LV4, pages.md D-4): the host's room: LIVE badge and
// viewer count over the camera, the chat, and the control bar (flip, mute,
// camera, End). Ending asks first, then opens the summary.
import clsx from "clsx";
import { Mic, MicOff, Radio, RefreshCw, Video, VideoOff } from "lucide-react";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { AdsHeader } from "@/components/ads/AdsHeader";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { useCameraPreview } from "@/controllers/use-camera";
import { useBroadcast } from "@/controllers/use-live";
import { LiveBadge, LiveColumn, ViewerCount } from "./live-parts";
import {
  CameraVideo,
  REACTIONS,
  RoomBanner,
  RoomCard,
  RoomStage,
  RoomComments,
  RoomDialog,
  RoomMedia,
} from "./LiveRoom";

function EndedRedirect({ to }: { to: string }) {
  const router = useRouter();
  useEffect(() => router.replace(to), [router, to]);
  return null;
}

const CONTROL =
  "grid size-9 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none";

export function BroadcastScreen({ id }: { id: string }) {
  const router = useRouter();
  const { state, end, retry } = useBroadcast(id);
  const camera = useCameraPreview();
  const [confirming, setConfirming] = useState(false);
  const [ending, setEnding] = useState(false);
  const [endFailed, setEndFailed] = useState(false);
  const stream = state.stream;

  const summary = `/dashboard/live/go/${id}/summary`;

  if (state.phase === "unavailable") {
    return (
      <LiveColumn testId="broadcast-denied" state="denied">
        <AdsHeader
          title="Go Live"
          backHref="/dashboard/live"
          backLabel="Back to runways"
        />
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="denied"
          icon={Radio}
          className="my-auto"
          title="Live is for designers"
          body="Designer accounts aged 18 and over can go live. You can still watch and comment."
          actionLabel="Browse Runways"
          actionHref="/dashboard/live"
        />
      </LiveColumn>
    );
  }

  if (state.phase === "ended") return <EndedRedirect to={summary} />;

  return (
    <RoomDialog label="Your live" onClose={() => setConfirming(true)}>
      <RoomStage
        card={
          <RoomCard loading={state.phase === "loading" || !stream}>
            {state.phase === "loading" || !stream ? (
              <div data-testid="broadcast-connecting" aria-busy="true">
                <div
                  className="absolute inset-x-4 top-4 flex items-center gap-2"
                  aria-hidden
                >
                  <SkeletonBlock
                    onMedia
                    className="h-6 w-[52px] rounded-pill"
                  />
                  <SkeletonBlock
                    onMedia
                    className="h-6 w-[52px] rounded-pill"
                  />
                </div>
                {state.phase === "error" ? (
                  <div className="absolute inset-x-4 top-[88px] flex flex-col gap-3">
                    <RoomBanner>Couldn&rsquo;t reach your live</RoomBanner>
                    <Button
                      kind="tonal"
                      size="sm"
                      onClick={retry}
                      className="self-start"
                    >
                      Try Again
                    </Button>
                  </div>
                ) : (
                  <RoomBanner>Connecting to the live…</RoomBanner>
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
                <div className="absolute inset-x-4 top-4 z-20 flex items-center gap-3 md:top-[27px]">
                  <LiveBadge />
                  <ViewerCount count={stream.viewers} plain className="px-0" />
                </div>
                {state.reconnecting ? (
                  <RoomBanner>Reconnecting… your connection is weak</RoomBanner>
                ) : null}
                <ul
                  aria-label="Reactions"
                  className="absolute right-4 top-[168px] z-20 flex flex-col gap-2"
                >
                  {REACTIONS.map((r) => (
                    <li
                      key={r.kind}
                      className="grid size-9 place-items-center text-[18px]"
                    >
                      <span aria-hidden>{r.glyph}</span>
                      <span className="sr-only">
                        {r.kind} {stream.reactions?.[r.kind] ?? 0}
                      </span>
                    </li>
                  ))}
                </ul>
                <div
                  role="toolbar"
                  aria-label="Broadcast controls"
                  className="absolute inset-x-4 bottom-6 z-20 flex items-center gap-3 md:inset-x-8 md:gap-[27px]"
                >
                  <button
                    type="button"
                    aria-label="Flip camera"
                    onClick={camera.flip}
                    className={CONTROL}
                  >
                    <RefreshCw size={22} aria-hidden />
                  </button>
                  <button
                    type="button"
                    aria-label={
                      camera.muted ? "Unmute microphone" : "Mute microphone"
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
                  </button>
                  <button
                    type="button"
                    aria-label={
                      camera.cameraOff ? "Turn camera on" : "Turn camera off"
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
                  </button>
                  <span className="flex-1" />
                  <button
                    type="button"
                    onClick={() => setConfirming(true)}
                    className="h-[42px] w-[85px] cursor-pointer rounded-xl border border-on-media-soft bg-immersive text-body font-bold text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
                  >
                    End
                  </button>
                </div>
              </>
            )}
          </RoomCard>
        }
        chat={
          stream && state.phase !== "loading" ? (
            <>
              {state.comments.length === 0 ? (
                <p
                  data-testid="broadcast-empty"
                  className="text-caption text-on-media max-md:pointer-events-auto max-md:absolute max-md:inset-x-4 max-md:bottom-[100px] max-md:z-10"
                >
                  Comments from viewers appear here. Share your live to get
                  people watching.
                </p>
              ) : (
                <RoomComments
                  comments={state.comments}
                  hostUsername={stream.host.username}
                  className="max-md:bottom-[96px]"
                />
              )}
            </>
          ) : null
        }
      />
      <Sheet
        open={confirming}
        onOpenChange={setConfirming}
        title="End Your Live?"
        centered
      >
        <p className="text-body text-text-2">
          Your live stops for everyone watching. You can post the recording as a
          Reel afterwards.
        </p>
        {endFailed ? (
          <p role="alert" className="mt-2 text-caption text-error">
            Couldn&rsquo;t end your live. Try again.
          </p>
        ) : null}
        <div className="mt-4 flex flex-col gap-2">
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
            End Live
          </Button>
          <Button kind="tonal" onClick={() => setConfirming(false)}>
            Keep Going
          </Button>
        </div>
      </Sheet>
    </RoomDialog>
  );
}
