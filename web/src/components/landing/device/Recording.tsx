"use client";

import { Pressable } from "@/components/ui/Pressable";
import {
  useCallback,
  useEffect,
  useId,
  useRef,
  useState,
  type CSSProperties,
  type RefObject,
} from "react";
import clsx from "clsx";
import {
  CLIP_THEMES,
  clipFile,
  type Clip,
  type ClipId,
} from "../landing-clips";
import { Glyph } from "../landing-glyphs";
import { PHONE_WIDTHS } from "../landing-pictures";
import { CONTROL, STATE } from "../landing-type";
import { motionMode, slowConnection } from "../motion/env";
import {
  DEVICE_SIZES,
  DeviceFrame,
  FRAME,
  SCREEN,
  type DeviceSize,
} from "./DeviceFrame";

// The recording player of the landing (spec C85 §1.7, §1.5). A recording
// plays once, muted and inline, when its device is at least 60% visible;
// pauses below 20%; resumes and never restarts; holds its last frame and
// offers Replay. One recording plays at a time on the whole page, a pair
// plays left then right, and Reduce Motion or a slow connection shows the
// poster and Play. Before a clip exists the screen is its still: A1's last
// frame, or today's Figma picture of the screen cropped to the screen; a
// still is never animated or overlaid.

export type Phase = "idle" | "playing" | "paused" | "ended";

const PLAY_RATIO = 0.6;
const PAUSE_RATIO = 0.2;
/** The 512 w file when the screen's device pixels are at most this wide, else the 704 w file. */
const SMALL_PX = 520;
const WEBM = 'video/webm; codecs="av01.0.05M.08"';
const MP4 = 'video/mp4; codecs="avc1.640028"';

// ---- one recording at a time, and pairs in order --------------------------

interface Member {
  group: string | undefined;
  order: number;
  /** Done for the next in its group: no recording, ended, out of view or paused by the viewer. */
  settled(): boolean;
  pause(): void;
  sync(): void;
}

let current: Member | null = null;
const members = new Set<Member>();

function claim(member: Member) {
  if (current && current !== member) current.pause();
  current = member;
}

function release(member: Member) {
  if (current === member) current = null;
}

function turn(member: Member): boolean {
  if (member.group === undefined) return true;
  for (const other of members)
    if (
      other !== member &&
      other.group === member.group &&
      other.order < member.order &&
      !other.settled()
    )
      return false;
  return true;
}

function wakeGroup(group: string | undefined) {
  if (group === undefined) return;
  for (const other of members) if (other.group === group) other.sync();
}

/** The recording playing now, for tests. */
export function playingNow(): boolean {
  return current !== null;
}

// ---- the player ------------------------------------------------------------

export interface RecordingOptions {
  /** Devices that play one after another share a group; `order` is their place (left first). */
  group?: string;
  order?: number;
  /** False holds the recording (How It Works plays only its active step). */
  active?: boolean;
}

export interface Player {
  clip: Clip;
  recorded: boolean;
  phase: Phase;
  /** The screen element the recording draws into. */
  screenRef: RefObject<HTMLDivElement | null>;
  /** The control's action: Pause, Replay or Play. */
  press(): void;
  /** The video showed a frame: it covers the poster from then on. */
  shown: boolean;
}

function visibleVideo(screen: HTMLElement | null): HTMLVideoElement | null {
  if (!screen) return null;
  for (const video of screen.querySelectorAll<HTMLVideoElement>(
    "video[data-clip-video]",
  ))
    if (video.getClientRects().length > 0) return video;
  return null;
}

function attach(video: HTMLVideoElement, id: ClipId) {
  if (video.dataset.attached) return;
  const theme = video.dataset.clipTheme as (typeof CLIP_THEMES)[number];
  const px = video.clientWidth * (window.devicePixelRatio || 1);
  const width = px <= SMALL_PX ? 512 : 704;
  for (const [ext, type] of [
    ["webm", WEBM],
    ["mp4", MP4],
  ] as const) {
    const source = document.createElement("source");
    source.src = clipFile(id, theme, width, ext);
    source.type = type;
    video.appendChild(source);
  }
  video.dataset.attached = String(width);
  video.load();
}

export function useRecording(
  clip: Clip,
  { group, order = 0, active = true }: RecordingOptions = {},
): Player {
  const recorded = clip.stage === "recording" && clip.id !== null;
  const screenRef = useRef<HTMLDivElement | null>(null);
  const [phase, setPhase] = useState<Phase>("idle");
  const [shown, setShown] = useState(false);
  const state = useRef({
    visible: 0,
    near: false,
    userPaused: false,
    ended: false,
    active,
  });
  const memberRef = useRef<Member | null>(null);

  const play = useCallback(() => {
    const video = visibleVideo(screenRef.current);
    const member = memberRef.current;
    if (!video || !clip.id || !video.paused) return;
    // the turn is taken when play is asked for, not when the first frame lands
    if (member) claim(member);
    attach(video, clip.id);
    video.muted = true;
    video.play().catch(() => {
      if (member) release(member);
      setPhase("paused");
    });
  }, [clip.id]);

  const pause = useCallback(() => {
    for (const video of screenRef.current?.querySelectorAll<HTMLVideoElement>(
      "video[data-clip-video]",
    ) ?? [])
      if (!video.paused) video.pause();
  }, []);

  const sync = useCallback(() => {
    const s = state.current;
    const member = memberRef.current;
    if (!recorded || !member) return;
    const allowed =
      motionMode() === "on" &&
      !slowConnection() &&
      s.active &&
      !s.userPaused &&
      !s.ended &&
      turn(member);
    if (allowed && s.visible >= PLAY_RATIO) play();
    else if (s.visible < PAUSE_RATIO || !s.active) pause();
  }, [recorded, play, pause]);

  useEffect(() => {
    state.current.active = active;
    sync();
  }, [active, sync]);

  useEffect(() => {
    const screen = screenRef.current;
    const device = screen?.closest<HTMLElement>("[data-device]");
    if (!recorded || !screen || !device || !clip.id) return;
    const id = clip.id;
    const member: Member = {
      group,
      order,
      settled: () =>
        state.current.ended ||
        state.current.userPaused ||
        state.current.visible < PAUSE_RATIO,
      pause,
      sync: () => sync(),
    };
    memberRef.current = member;
    members.add(member);

    const videos = [
      ...screen.querySelectorAll<HTMLVideoElement>("video[data-clip-video]"),
    ];
    const onPlaying = () => {
      claim(member);
      setShown(true);
      setPhase("playing");
    };
    const onPause = (event: Event) => {
      if ((event.currentTarget as HTMLVideoElement).ended) return;
      setPhase("paused");
      release(member);
      wakeGroup(group);
    };
    const onEnded = () => {
      state.current.ended = true;
      setPhase("ended");
      release(member);
      wakeGroup(group);
    };
    for (const video of videos) {
      video.addEventListener("playing", onPlaying);
      video.addEventListener("pause", onPause);
      video.addEventListener("ended", onEnded);
    }

    const seen =
      typeof IntersectionObserver === "function"
        ? new IntersectionObserver(
            ([entry]) => {
              state.current.visible = entry.intersectionRatio;
              sync();
              wakeGroup(group);
            },
            { threshold: [0, PAUSE_RATIO, PLAY_RATIO] },
          )
        : null;
    // The sources attach once the device is within one viewport, unless
    // the visitor asked for less motion or is on a slow connection.
    const near =
      typeof IntersectionObserver === "function"
        ? new IntersectionObserver(
            ([entry]) => {
              if (!entry.isIntersecting || state.current.near) return;
              state.current.near = true;
              if (motionMode() !== "on" || slowConnection()) return;
              const video = visibleVideo(screen);
              if (video) attach(video, id);
            },
            { rootMargin: "100% 0px 100% 0px" },
          )
        : null;
    seen?.observe(device);
    near?.observe(device);

    return () => {
      seen?.disconnect();
      near?.disconnect();
      for (const video of videos) {
        video.removeEventListener("playing", onPlaying);
        video.removeEventListener("pause", onPause);
        video.removeEventListener("ended", onEnded);
      }
      pause();
      release(member);
      members.delete(member);
      memberRef.current = null;
    };
  }, [recorded, clip.id, group, order, pause, sync]);

  const press = useCallback(() => {
    const s = state.current;
    if (phase === "playing") {
      s.userPaused = true;
      pause();
      return;
    }
    if (phase === "ended") {
      for (const video of screenRef.current?.querySelectorAll<HTMLVideoElement>(
        "video[data-clip-video]",
      ) ?? [])
        video.currentTime = 0;
      s.ended = false;
    }
    s.userPaused = false;
    play();
  }, [phase, pause, play]);

  return { clip, recorded, phase, screenRef, press, shown };
}

// ---- the screen ------------------------------------------------------------

/** Today's picture holds the bezel too: it is laid out at the frame's size, so only its screen shows. */
const PICTURE_CROP: CSSProperties = {
  position: "absolute",
  left: `${(-SCREEN.x / SCREEN.width) * 100}%`,
  top: `${(-SCREEN.y / SCREEN.height) * 100}%`,
  width: `${(FRAME.width / SCREEN.width) * 100}%`,
  maxWidth: "none",
  height: "auto",
};

const FILL = "absolute inset-0 block size-full object-cover";

/** A1's stills and posters: the first and last frames, 704 by 1530 (CLIPS.md). */
const POSTER = { width: 704, height: 1530 } as const;

export function Recording({
  player,
  sizes,
  className,
}: {
  player: Player;
  /** The `sizes` attribute: how wide the device is laid out. */
  sizes: string;
  className?: string;
}) {
  const { clip, recorded, screenRef, shown } = player;
  return (
    <div
      ref={screenRef}
      data-recording-screen={clip.stage}
      className={clsx("absolute inset-0", className)}
    >
      {CLIP_THEMES.map((theme) => (
        <div key={theme} data-ln-theme={theme} className="absolute inset-0">
          {clip.stage === "picture" && clip.picture ? (
            // eslint-disable-next-line @next/next/no-img-element -- static host, no optimizer: variants are generated ahead
            <img
              src={`/landing/phone-${clip.picture}-${theme}.w822.webp`}
              srcSet={PHONE_WIDTHS.map(
                (w) =>
                  `/landing/phone-${clip.picture}-${theme}.w${w}.webp ${w}w`,
              ).join(", ")}
              sizes={sizes}
              width={FRAME.width}
              height={FRAME.height}
              alt={clip.alt}
              loading="lazy"
              decoding="async"
              draggable={false}
              data-still=""
              style={PICTURE_CROP}
            />
          ) : null}
          {clip.stage === "still" && clip.id ? (
            // eslint-disable-next-line @next/next/no-img-element -- A1's still, a static file
            <img
              src={clipFile(clip.id, theme, "last")}
              width={POSTER.width}
              height={POSTER.height}
              alt={clip.alt}
              loading="lazy"
              decoding="async"
              draggable={false}
              data-still=""
              className={FILL}
            />
          ) : null}
          {recorded && clip.id ? (
            <>
              {/* eslint-disable @next/next/no-img-element -- the clip's own first and last frames, static files */}
              <img
                src={clipFile(clip.id, theme, "first")}
                width={POSTER.width}
                height={POSTER.height}
                alt=""
                loading="lazy"
                decoding="async"
                draggable={false}
                data-poster="first"
                className={clsx(FILL, "motion-reduce:hidden")}
              />
              <img
                src={clipFile(clip.id, theme, "last")}
                width={POSTER.width}
                height={POSTER.height}
                alt=""
                loading="lazy"
                decoding="async"
                draggable={false}
                data-poster="last"
                className={clsx(FILL, "hidden motion-reduce:block")}
              />
              {/* eslint-enable @next/next/no-img-element */}
              <video
                data-clip-video=""
                data-clip-theme={theme}
                aria-label={clip.alt}
                muted
                playsInline
                preload="none"
                disablePictureInPicture
                disableRemotePlayback
                controlsList="nodownload nofullscreen noremoteplayback"
                className={clsx(
                  FILL,
                  "no-native-controls pointer-events-none",
                  shown ? "opacity-100" : "opacity-0",
                )}
              />
            </>
          ) : null}
        </div>
      ))}
    </div>
  );
}

// ---- the control -----------------------------------------------------------

const LABEL: Record<Phase, "Play" | "Pause" | "Replay"> = {
  idle: "Play",
  paused: "Play",
  playing: "Pause",
  ended: "Replay",
};
const GLYPH = { Play: "play", Pause: "pause", Replay: "replay" } as const;

/** The 44 px circle under the device: Pause while playing, Replay when ended, Play otherwise. */
export function RecordingControl({ player }: { player: Player }) {
  const describedBy = useId();
  const label = LABEL[player.phase];
  return (
    <>
      <Pressable
        type="button"
        data-device-control=""
        aria-label={label}
        aria-describedby={describedBy}
        onClick={player.press}
        className={clsx(
          "grid size-11 place-items-center rounded-full text-ln-text",
          STATE.control,
          CONTROL,
        )}
      >
        <Glyph name={GLYPH[label]} size={20} />
      </Pressable>
      <span id={describedBy} className="sr-only">
        {player.clip.alt}
      </span>
    </>
  );
}

/** A device showing one clip at its band size: the frame, the screen and, once the clip is a recording, its control. */
export function Device({
  clip,
  size,
  group,
  order,
  active,
  sizes,
  className,
}: {
  clip: Clip;
  size: DeviceSize;
  /** The `sizes` attribute of the screen picture, where the size's own does not fit. */
  sizes?: string;
  className?: string;
} & RecordingOptions) {
  const player = useRecording(clip, { group, order, active });
  return (
    <DeviceFrame
      kind={clip.device}
      size={size}
      className={className}
      control={player.recorded ? <RecordingControl player={player} /> : null}
    >
      <Recording player={player} sizes={sizes ?? DEVICE_SIZES[size]} />
    </DeviceFrame>
  );
}
