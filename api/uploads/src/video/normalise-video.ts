import { spawn, type ChildProcessByStdio } from "node:child_process";
import { mkdtemp, readFile, rm, stat, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { Readable, Writable } from "node:stream";
import { ApiError } from "../errors/api-error";
import { DEMUXER, detectVideoContainer } from "./container";
import {
  CHILD_ENV,
  sandboxed,
  type Command,
  type ResourceCaps,
  type SandboxMode,
} from "./sandbox";
import { SECCOMP_FD } from "./seccomp-filter";

/**
 * Video before the upload gate (ruling C25): the gate only ever sees a clip
 * this gateway re-encoded itself. The container header is never believed:
 * the clip is decoded and re-encoded to one video stream at a constant frame
 * rate and bounded size, with audio, subtitles, data streams, chapters and
 * every metadata block dropped, and the length is what the decoder counted,
 * measured again on the output. Anything that will not decode cleanly, or
 * runs past the limit, is refused: nothing is judged on a part of a clip.
 *
 * What ffmpeg may touch is as small as it can be made: the demuxer is forced
 * from the magic bytes (MP4/MOV or Matroska/WebM only, so it never probes and
 * a playlist inside the file is not read), only the `file` protocol is
 * allowed (no http, tcp, hls, concat, crypto), the decoder refuses a picture
 * size past `maxInputPixels` whatever the header says, a container may not
 * point at data outside itself, and the process runs in a sandbox with no
 * network, a read-only system, write access to its own temporary directory
 * alone, and a cap on memory and CPU time (./sandbox.ts). The output is capped
 * at the gate's own byte limit (`-fs`), so a clip too heavy to re-encode under
 * it is refused here as too large, not read whole into memory and then refused
 * by the gate.
 */
export interface VideoLimits {
  /** Same as api/moderation's VIDEO_MAX_SECONDS. */
  maxSeconds: number;
  /** Long edge in pixels; smaller clips are never enlarged. */
  maxEdge: number;
  fps: number;
  /** Pixels in one source picture; the decoder stops at a bigger one (8K UHD). */
  maxInputPixels: number;
  /** The largest output ffmpeg may write; api/moderation's MAX_VIDEO_BYTES. */
  maxOutputBytes: number;
  /** For the whole job, both passes. */
  timeoutMs: number;
  /** What one ffmpeg run may use. */
  caps: ResourceCaps;
  ffmpeg: string;
  /** Anything but "bwrap" is for unit tests that never start a real ffmpeg. */
  sandbox: SandboxMode;
}

export const DEFAULT_VIDEO_LIMITS: VideoLimits = {
  maxSeconds: 120,
  maxEdge: 1280,
  fps: 30,
  maxInputPixels: 7680 * 4320,
  maxOutputBytes: 100 * 1024 * 1024,
  timeoutMs: 120_000,
  caps: { memoryBytes: 4 * 1024 ** 3, cpuSeconds: 300 },
  ffmpeg: "ffmpeg",
  sandbox: "bwrap",
};

export interface NormalisedVideo {
  /** MP4, one H.264 video stream, no audio, no metadata. */
  data: Buffer;
  /** A JPEG still taken from the output, for the poster. */
  poster: Buffer;
  /** Counted by decoding the output. */
  seconds: number;
  frames: number;
}

/** What one ffmpeg run reported: `-progress` lines and anything on stderr. */
export interface FfmpegResult {
  exitCode: number | null;
  stderr: string;
  /** The last `out_time_us` (microseconds written so far); 0 when none. */
  outTimeUs: number;
  /** The last `frame` count; 0 when none. */
  frames: number;
  /** Stopped by `stopAtUs` or the timeout. */
  stopped: "limit" | "timeout" | null;
}

export type RunFfmpeg = (
  binary: string,
  args: string[],
  opts: {
    stopAtUs: number;
    timeoutMs: number;
    cwd: string;
    /** A compiled seccomp filter, passed to the child as file descriptor SECCOMP_FD. */
    seccomp?: Buffer;
  },
) => Promise<FfmpegResult>;

/**
 * ffmpeg as a child process: no shell, the arguments are an array, and none
 * of the service's environment (credentials included) is passed on.
 */
export const runFfmpeg: RunFfmpeg = (
  binary,
  args,
  { stopAtUs, timeoutMs, cwd, seccomp },
) =>
  new Promise((resolve, reject) => {
    const child = spawn(binary, args, {
      stdio: seccomp
        ? ["ignore", "pipe", "pipe", "pipe"]
        : ["ignore", "pipe", "pipe"],
      env: { ...CHILD_ENV },
      cwd,
    }) as ChildProcessByStdio<null, Readable, Readable>;
    if (seccomp) {
      // The filter goes in through the pipe; a child that never reads it (it failed to start) is not an error here.
      const filter = child.stdio[SECCOMP_FD] as Writable;
      filter.on("error", () => undefined);
      filter.end(seccomp);
    }
    const result: FfmpegResult = {
      exitCode: null,
      stderr: "",
      outTimeUs: 0,
      frames: 0,
      stopped: null,
    };
    const stop = (why: "limit" | "timeout") => {
      result.stopped ??= why;
      child.kill("SIGKILL");
    };
    const timer = setTimeout(() => stop("timeout"), timeoutMs);
    let pending = "";
    child.stdout.on("data", (chunk: Buffer) => {
      const lines = (pending + chunk.toString("utf8")).split("\n");
      pending = lines.pop() ?? "";
      for (const line of lines) {
        const [key, value] = line.trim().split("=");
        if (key === "out_time_us" || key === "out_time_ms") {
          const us = Number(value);
          if (Number.isFinite(us) && us > result.outTimeUs)
            result.outTimeUs = us;
          if (result.outTimeUs > stopAtUs) stop("limit");
        } else if (key === "frame") {
          result.frames = Number(value) || result.frames;
        }
      }
    });
    child.stderr.on("data", (chunk: Buffer) => {
      if (result.stderr.length < 4096) result.stderr += chunk.toString("utf8");
    });
    child.on("error", (error) => {
      clearTimeout(timer);
      reject(error);
    });
    child.on("close", (code) => {
      clearTimeout(timer);
      result.exitCode = code;
      resolve(result);
    });
  });

const tooLong = (limits: VideoLimits) =>
  new ApiError(422, "video_too_long", "That video is too long", {
    max_seconds: limits.maxSeconds,
  });

/** The re-encoded clip is over what the gate takes (its `file_too_large`). */
const tooLarge = (limits: VideoLimits) =>
  new ApiError(413, "file_too_large", "That file is too large", {
    max_bytes: limits.maxOutputBytes,
  });

const unreadable = () =>
  new ApiError(
    422,
    "undecodable_video",
    "That video couldn't be read — try another one",
  );

const unsupported = () =>
  new ApiError(415, "unsupported_type", "Upload an MP4, MOV or WebM video");

/** The sandbox or ffmpeg is missing or cannot start: ours to fix, not the person's clip. */
const unavailable = () =>
  new ApiError(
    503,
    "service_unavailable",
    "Video uploads are temporarily unavailable; try again shortly",
    { reason: "video_tools_unavailable", retry_after: 30 },
  );

/** Anything not a clean, complete run is unreadable; the gate never gets a part. */
const clean = (run: FfmpegResult): boolean =>
  run.stopped === null && run.exitCode === 0 && run.stderr.trim() === "";

export const normaliseVideo = async (
  input: Buffer,
  limits: VideoLimits = DEFAULT_VIDEO_LIMITS,
  run: RunFfmpeg = runFfmpeg,
): Promise<NormalisedVideo> => {
  // Before anything is written or run: only a clip in an accepted container
  // gets to ffmpeg, and ffmpeg is told which demuxer to use.
  const container = detectVideoContainer(input);
  if (!container) throw unsupported();
  const demuxer = DEMUXER[container];
  const dir = await mkdtemp(join(tmpdir(), "apparule-video-"));
  const source = join(dir, "in.bin");
  const target = join(dir, "out.mp4");
  const stopAtUs = limits.maxSeconds * 1_000_000;
  const common = [
    "-hide_banner",
    "-nostdin",
    "-v",
    "error",
    "-progress",
    "pipe:1",
  ];
  /**
   * Local files only, no data references out of the container, no picture
   * past the pixel limit, and the demuxer named, never probed. Only the mov
   * demuxer has data references (and refuses an option it does not have).
   * The decoder counts the padded buffer it allocates, so the second pass, on
   * our own bounded output, gets twice the longest edge squared.
   */
  const reading = (format: string, pixels: number) => [
    "-max_pixels",
    String(pixels),
    ...(format === "mov" ? ["-enable_drefs", "0"] : []),
    "-protocol_whitelist",
    "file",
    "-f",
    format,
  ];
  const started = Date.now();
  const left = () => Math.max(1, limits.timeoutMs - (Date.now() - started));
  const execute = async (args: string[]): Promise<FfmpegResult> => {
    let command: Command;
    try {
      command = sandboxed(
        limits.sandbox,
        dir,
        limits.ffmpeg,
        args,
        limits.caps,
      );
    } catch {
      // No seccomp filter for this machine's architecture: the sandbox cannot be built, and the clip never runs bare.
      throw unavailable();
    }
    let result: FfmpegResult;
    try {
      result = await run(command.binary, command.args, {
        stopAtUs,
        timeoutMs: left(),
        cwd: dir,
        seccomp: command.seccomp,
      });
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code === "ENOENT")
        throw unavailable();
      throw unreadable();
    }
    // bubblewrap's own failures (no user namespaces, a bad mount) are not the clip's.
    if (result.stderr.startsWith("bwrap:")) throw unavailable();
    return result;
  };
  try {
    await writeFile(source, input);
    const edge = limits.maxEdge;
    const encoded = await execute([
      ...common,
      ...reading(demuxer, limits.maxInputPixels),
      "-i",
      source,
      "-map",
      "0:v:0",
      "-an",
      "-sn",
      "-dn",
      "-map_metadata",
      "-1",
      "-map_chapters",
      "-1",
      "-vf",
      `scale='min(${edge},iw)':'min(${edge},ih)':force_original_aspect_ratio=decrease:force_divisible_by=2,fps=${limits.fps}`,
      "-c:v",
      "libx264",
      "-preset",
      "veryfast",
      "-crf",
      "26",
      "-profile:v",
      "main",
      "-pix_fmt",
      "yuv420p",
      "-movflags",
      "+faststart",
      "-fs",
      String(limits.maxOutputBytes),
      "-protocol_whitelist",
      "file",
      "-f",
      "mp4",
      target,
    ]);
    if (encoded.stopped === "limit") throw tooLong(limits);
    if (!clean(encoded) || encoded.frames < 1) throw unreadable();
    // ffmpeg stops writing at the cap, so an output that reaches it was cut short: refused, never read or handed on.
    if ((await stat(target)).size >= limits.maxOutputBytes)
      throw tooLarge(limits);

    // The length is what a decoder counts on the clip we will hand over.
    const decoded = await execute([
      ...common,
      ...reading("mov", 2 * limits.maxEdge * limits.maxEdge),
      "-i",
      target,
      "-map",
      "0:v:0",
      "-f",
      "null",
      "-",
    ]);
    if (decoded.stopped === "limit") throw tooLong(limits);
    if (!clean(decoded) || decoded.frames < 1) throw unreadable();
    const seconds = decoded.outTimeUs / 1_000_000;
    if (seconds > limits.maxSeconds) throw tooLong(limits);

    // The poster is one frame of our own output, taken about a second in.
    const still = join(dir, "poster.jpg");
    const posterRun = await execute([
      ...common,
      ...reading("mov", 2 * limits.maxEdge * limits.maxEdge),
      "-ss",
      String(Math.min(1, seconds / 2)),
      "-i",
      target,
      "-map",
      "0:v:0",
      "-frames:v",
      "1",
      "-q:v",
      "3",
      "-protocol_whitelist",
      "file",
      "-f",
      "mjpeg",
      still,
    ]);
    if (posterRun.stopped !== null || posterRun.exitCode !== 0)
      throw unreadable();

    return {
      data: await readFile(target),
      poster: await readFile(still),
      seconds,
      frames: decoded.frames,
    };
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
};
