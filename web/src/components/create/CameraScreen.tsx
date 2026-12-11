"use client";

// Capture screen of the story and Reel creators (Figma "Story Creator ·
// Capture", "Reel Creator · Record" and their Loading frames): the camera in a
// 9:16 card on the immersive ground (full screen on a phone) with close,
// the timer chip, the flash, timer and effects tools, the hint, the Story and
// Reel switch, gallery, shutter and flip. Camera trouble and no access are
// dialogs of the provider; this screen is the ready and the starting camera.
// Story: tap for a photo, hold for a clip. Reel: hold to record, or tap to
// start and tap again to stop.
import { FileInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import {
  ImageIcon,
  RefreshCw,
  Shirt,
  Sparkles,
  Timer,
  X,
  Zap,
  type LucideIcon,
} from "lucide-react";
import {
  useEffect,
  useRef,
  useState,
  type KeyboardEvent,
  type PointerEvent,
  type ReactNode,
} from "react";
import type {
  CapturedMedia,
  useCamera,
} from "@/controllers/use-creator-camera";
import { readClip } from "@/lib/clip";
import type { CreatorKind } from "@/lib/creator-limits";
import { LIMITS } from "@/lib/creator-limits";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

type Camera = ReturnType<typeof useCamera>;

const HOLD_MS = 250;
const SELF_TIMER_SECONDS = 3;
const IMAGE_ACCEPT = "image/jpeg,image/png,image/webp";
const GALLERY_ACCEPT = `${IMAGE_ACCEPT},video/mp4,video/quicktime,video/webm`;

export function formatClock(ms: number): string {
  const total = Math.floor(ms / 1000);
  return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, "0")}`;
}

function Tool({
  icon: Icon,
  label,
  disabled,
  pressed,
  onClick,
}: {
  icon: LucideIcon;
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
        "grid size-11 place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard motion-reduce:transition-none",
        "enabled:cursor-pointer enabled:hover:bg-media-pill enabled:active:bg-scrim/70",
        "disabled:cursor-not-allowed disabled:opacity-40",
        pressed && "bg-media-pill",
      )}
    >
      <Icon
        size={20}
        strokeWidth={1.8}
        aria-hidden
        className="drop-shadow-[0_1px_2px_rgba(14,18,32,0.55)]"
      />
    </Pressable>
  );
}

export function CameraScreen({
  kind,
  camera,
  starting,
  designer,
  videoAvailable = true,
  reelAvailable = true,
  limitNote,
  onClose,
  onKind,
  onCaptured,
  onGalleryError,
  lookTagged,
  onTagLook,
}: {
  kind: CreatorKind;
  camera: Camera;
  /** The camera is starting: the Loading frame. */
  starting: boolean;
  designer: boolean;
  /** False where the deployment takes no clips: a story is a photo, nothing is held or picked as video. */
  videoAvailable?: boolean;
  /** False where the deployment runs no transcoder: the Reel mode is not offered. */
  reelAvailable?: boolean;
  /** A line about the last pick (a clip over the limit). */
  limitNote: string | null;
  onClose: () => void;
  onKind: (kind: CreatorKind) => void;
  onCaptured: (media: CapturedMedia) => void;
  onGalleryError: (kind: "photo" | "video") => void;
  lookTagged: boolean;
  onTagLook: () => void;
}) {
  const t = useT();
  const limit = LIMITS[kind];
  const holdTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const held = useRef(false);
  const locked = useRef(false);
  const photoOnly = useRef(false);
  const fileInput = useRef<HTMLInputElement>(null);
  const [selfTimer, setSelfTimer] = useState(false);
  const [countdown, setCountdown] = useState<number | null>(null);
  const [busy, setBusy] = useState(false);
  const {
    recording,
    status,
    elapsedMs,
    torchOn,
    torchSupported,
    attachVideo,
    flip,
    toggleTorch,
    takePhoto,
    startRecording,
    stopRecording,
  } = camera;
  const ready = status === "ready" && !starting;

  const capture = async () => {
    if (kind === "story") {
      setBusy(true);
      try {
        onCaptured(await takePhoto());
      } catch {
        onGalleryError("photo");
      } finally {
        setBusy(false);
      }
      return;
    }
    locked.current = true;
    startRecording();
  };

  const trigger = () => {
    if (!selfTimer) {
      void capture();
      return;
    }
    setCountdown(SELF_TIMER_SECONDS);
  };

  const captureRef = useRef(capture);
  useEffect(() => {
    captureRef.current = capture;
  });
  useEffect(() => {
    if (countdown === null) return;
    const tick = setTimeout(() => {
      if (countdown <= 1) {
        setCountdown(null);
        void captureRef.current();
      } else {
        setCountdown(countdown - 1);
      }
    }, 1000);
    return () => clearTimeout(tick);
  }, [countdown]);

  const press = () => {
    if (!ready || busy || countdown !== null) return;
    if (recording) {
      stopRecording();
      locked.current = false;
      return;
    }
    held.current = false;
    if (kind === "story" && !videoAvailable) {
      photoOnly.current = true;
      return;
    }
    holdTimer.current = setTimeout(() => {
      holdTimer.current = null;
      held.current = true;
      locked.current = false;
      startRecording();
    }, HOLD_MS);
  };

  const release = () => {
    if (photoOnly.current) {
      photoOnly.current = false;
      trigger();
      return;
    }
    if (holdTimer.current) {
      // A tap: a photo for a story, the start of a locked recording for a Reel.
      clearTimeout(holdTimer.current);
      holdTimer.current = null;
      trigger();
      return;
    }
    if (held.current && recording) {
      held.current = false;
      stopRecording();
    }
  };

  const onPointerDown = (event: PointerEvent<HTMLButtonElement>) => {
    event.currentTarget.setPointerCapture(event.pointerId);
    press();
  };

  const onKeyDown = (event: KeyboardEvent<HTMLButtonElement>) => {
    if (event.key !== " " && event.key !== "Enter") return;
    event.preventDefault();
    if (event.repeat) return;
    if (event.key === "Enter") {
      if (recording) stopRecording();
      else if (ready && !busy) trigger();
      return;
    }
    press();
  };

  const onKeyUp = (event: KeyboardEvent<HTMLButtonElement>) => {
    if (event.key === " ") release();
  };

  useEffect(
    () => () => {
      if (holdTimer.current) clearTimeout(holdTimer.current);
    },
    [],
  );

  const pick = async (file: File | undefined) => {
    if (!file) return;
    if (!videoAvailable && !file.type.startsWith("image/")) {
      onGalleryError("photo");
      return;
    }
    if (file.type.startsWith("image/")) {
      const url = URL.createObjectURL(file);
      onCaptured({
        file,
        previewUrl: url,
        kind: "photo",
        durationMs: 0,
        posterUrl: url,
      });
      return;
    }
    try {
      const clip = await readClip(file);
      onCaptured({
        file,
        previewUrl: clip.url,
        kind: "video",
        durationMs: clip.durationMs,
        posterUrl: clip.posterUrl,
      });
    } catch {
      onGalleryError("video");
    }
  };

  const hint =
    limitNote ??
    (kind === "story"
      ? videoAvailable
        ? tNow("Tap for photo, hold for video · up to {maxSeconds} s", {
            maxSeconds: limit.maxSeconds,
          })
        : tNow("Tap for photo")
      : tNow("Hold to record · up to {maxSeconds} s", {
          maxSeconds: limit.maxSeconds,
        }));

  const photoShutter = kind === "story";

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
          data-testid="creator-capture"
          data-kind={kind}
          data-state-name={starting ? "loading" : "ready"}
          className="fixed inset-0 z-40 flex items-center justify-center bg-immersive text-on-media outline-none"
        >
          <RadixDialog.Title className="sr-only">
            {kind === "story" ? t("Story Creator") : t("Reel Creator")}
          </RadixDialog.Title>
          <div
            className={clsx(
              "relative isolate overflow-hidden bg-immersive",
              "max-md:fixed max-md:inset-0",
              "md:h-[calc(100dvh-80px)] md:aspect-[378/820] md:rounded-3xl",
            )}
          >
            {/* The live picture sits under the chrome; the loading frame has none. */}
            <video
              ref={attachVideo}
              muted
              playsInline
              autoPlay
              aria-hidden
              className={clsx(
                "absolute inset-0 size-full object-cover",
                ready ? "opacity-100" : "opacity-0",
              )}
            />
            <div
              aria-hidden
              className="pointer-events-none absolute inset-x-0 top-0 h-32 bg-gradient-to-b from-scrim/45 to-transparent"
            />

            <Pressable
              type="button"
              aria-label={t("Close")}
              onClick={onClose}
              className="absolute start-3 top-[44px] z-20 grid size-11 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-media-pill active:bg-scrim/70 motion-reduce:transition-none"
            >
              <X
                size={22}
                strokeWidth={1.8}
                aria-hidden
                className="drop-shadow-[0_1px_2px_rgba(14,18,32,0.55)]"
              />
            </Pressable>

            <div
              data-testid="creator-timer"
              className="absolute start-1/2 top-[53px] z-20 flex h-6 -translate-x-1/2 rtl:translate-x-1/2 items-center gap-1.5 rounded-pill border border-on-media-soft/30 bg-media-pill px-2.5 text-micro font-semibold text-on-media tnum"
            >
              <span
                aria-hidden
                className={clsx(
                  "size-1.5 rounded-pill",
                  recording ? "bg-error" : "bg-accent",
                )}
              />
              <span>
                {formatClock(elapsedMs)} / {formatClock(limit.maxMs)}
              </span>
            </div>

            <div className="absolute start-3 top-[88px] z-20 flex flex-col gap-0.5">
              <Tool
                icon={Zap}
                label={t("Flash")}
                disabled={!ready || !torchSupported}
                pressed={torchOn}
                onClick={() => void toggleTorch()}
              />
              <Tool
                icon={Timer}
                label={t("Timer")}
                disabled={!ready || recording}
                pressed={selfTimer}
                onClick={() => setSelfTimer((on) => !on)}
              />
              {kind === "story" ? (
                <Tool icon={Sparkles} label={t("Effects")} disabled />
              ) : (
                <>
                  <Tool icon={Sparkles} label={t("Effects")} disabled />
                  {designer ? (
                    <Tool
                      icon={Shirt}
                      label={t("Tag a look")}
                      disabled={!ready || recording}
                      pressed={lookTagged}
                      onClick={onTagLook}
                    />
                  ) : null}
                </>
              )}
            </div>

            {starting ? (
              <div
                role="status"
                className="absolute inset-x-0 top-[41%] z-10 flex flex-col items-center gap-3 text-body-lg"
              >
                <span
                  aria-hidden
                  className="size-10 animate-spin rounded-pill border-[2.5px] border-on-media border-t-transparent motion-reduce:animate-none"
                />
                <span>{t("Starting the camera")}</span>
              </div>
            ) : null}

            {countdown !== null && countdown > 0 ? (
              <div
                role="status"
                aria-live="assertive"
                className="absolute inset-0 z-10 grid place-items-center font-display text-display font-bold text-on-media"
              >
                {countdown}
              </div>
            ) : null}

            <div className="absolute inset-x-0 bottom-[22%] z-20 flex flex-col items-center gap-4">
              <p
                data-testid="creator-hint"
                className="rounded-pill bg-media-pill px-3 py-1.5 text-micro text-on-media"
              >
                {hint}
              </p>
              <div
                role="group"
                aria-label={t("Capture mode")}
                className="flex h-9 items-center gap-1 rounded-pill bg-media-pill px-1"
              >
                {(reelAvailable
                  ? (["story", "reel"] as const)
                  : (["story"] as const)
                ).map((mode) => (
                  <ModeChip
                    key={mode}
                    selected={mode === kind}
                    disabled={recording}
                    onClick={() => {
                      if (mode !== kind) onKind(mode);
                    }}
                  >
                    {mode === "story" ? t("Story") : t("Reel")}
                  </ModeChip>
                ))}
              </div>
              <div className="flex w-full items-center justify-between px-6">
                <Pressable
                  type="button"
                  aria-label={t("Gallery")}
                  disabled={!ready || recording}
                  onClick={() => fileInput.current?.click()}
                  className="grid size-11 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-media-pill active:bg-scrim/70 disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none"
                >
                  <ImageIcon
                    size={20}
                    strokeWidth={1.8}
                    aria-hidden
                    className="drop-shadow-[0_1px_2px_rgba(14,18,32,0.55)]"
                  />
                </Pressable>
                <Pressable
                  type="button"
                  aria-label={
                    photoShutter ? t("Take photo") : t("Hold to record")
                  }
                  aria-pressed={recording}
                  disabled={!ready && !starting}
                  data-testid="creator-shutter"
                  data-recording={recording || undefined}
                  onPointerDown={onPointerDown}
                  onPointerUp={release}
                  onPointerCancel={release}
                  onKeyDown={onKeyDown}
                  onKeyUp={onKeyUp}
                  className={clsx(
                    "relative grid size-[58px] touch-none place-items-center rounded-pill border-[3px] border-on-media transition-transform duration-120 ease-standard motion-reduce:transition-none",
                    "cursor-pointer active:scale-95 motion-reduce:active:scale-100",
                    !ready && "cursor-not-allowed opacity-40",
                  )}
                >
                  <span
                    aria-hidden
                    className={clsx(
                      "block transition-all duration-120 ease-standard motion-reduce:transition-none",
                      recording
                        ? "size-6 rounded-md bg-error"
                        : photoShutter
                          ? "size-[46px] rounded-pill bg-on-media"
                          : "size-[46px] rounded-pill bg-transparent",
                    )}
                  />
                </Pressable>
                <Pressable
                  type="button"
                  aria-label={t("Flip camera")}
                  disabled={!ready || recording}
                  onClick={flip}
                  className="grid size-11 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-media-pill active:bg-scrim/70 disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none"
                >
                  <RefreshCw
                    size={20}
                    strokeWidth={1.8}
                    aria-hidden
                    className="drop-shadow-[0_1px_2px_rgba(14,18,32,0.55)]"
                  />
                </Pressable>
              </div>
            </div>
            <FileInput
              ref={fileInput}
              accept={videoAvailable ? GALLERY_ACCEPT : IMAGE_ACCEPT}
              hidden
              data-testid="creator-gallery-input"
              onChange={(event) => {
                void pick(event.target.files?.[0]);
                event.target.value = "";
              }}
            />
          </div>
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}

function ModeChip({
  selected,
  disabled,
  onClick,
  children,
}: {
  selected: boolean;
  disabled?: boolean;
  onClick: () => void;
  children: ReactNode;
}) {
  return (
    <Pressable
      type="button"
      aria-pressed={selected}
      disabled={disabled}
      onClick={onClick}
      className={clsx(
        "relative flex h-8 cursor-pointer flex-col items-center justify-center rounded-pill px-3 text-micro transition-colors duration-120 ease-standard motion-reduce:transition-none",
        "hover:bg-scrim/40 active:bg-scrim/70 disabled:cursor-not-allowed disabled:opacity-40",
        selected ? "font-semibold text-on-media" : "text-on-media-soft",
      )}
    >
      {children}
      {selected ? (
        <span
          aria-hidden
          className="absolute bottom-0.5 size-[3px] rounded-pill bg-on-media"
        />
      ) : null}
    </Pressable>
  );
}
