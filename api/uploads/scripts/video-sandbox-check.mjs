// Runs the video sandbox for real, inside the built image (make check-video-sandbox):
// a clip is normalised under bubblewrap and prlimit, and the sandbox is shown to
// confine what it claims to. Needs ffmpeg and bubblewrap and a kernel that lets a
// container create user namespaces; exits 1 on the first thing that does not hold.
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import process from "node:process";
import {
  DEFAULT_VIDEO_LIMITS,
  normaliseVideo,
} from "/app/dist/video/normalise-video.js";
import { sandboxed } from "/app/dist/video/sandbox.js";

const work = mkdtempSync(join(tmpdir(), "video-sandbox-check-"));
const say = (line) => process.stdout.write(`${line}\n`);
let failures = 0;
const check = (name, ok, detail = "") => {
  say(`${ok ? "ok  " : "FAIL"} ${name}${detail ? `: ${detail}` : ""}`);
  if (!ok) failures += 1;
};

const make = (name, ...args) => {
  const out = join(work, name);
  const made = spawnSync(
    "ffmpeg",
    ["-hide_banner", "-v", "error", ...args, out],
    { encoding: "utf8" },
  );
  if (made.status !== 0)
    throw new Error(`ffmpeg could not make ${name}: ${made.stderr}`);
  return readFileSync(out);
};
const source = (size) => [
  "-f",
  "lavfi",
  "-i",
  `testsrc=size=${size}:rate=15`,
  "-t",
  "2",
];
const mp4 = make(
  "clip.mp4",
  ...source("320x240"),
  "-c:v",
  "libx264",
  "-pix_fmt",
  "yuv420p",
);
const mkv = make(
  "clip.mkv",
  ...source("320x240"),
  "-c:v",
  "libx264",
  "-pix_fmt",
  "yuv420p",
);

const refusal = async (promise) =>
  promise.then(
    () => null,
    (error) => ({ status: error.status, code: error.response?.error?.code }),
  );

try {
  // 1. Real normalisation, under the sandbox, of both containers.
  for (const [name, clip] of [
    ["MP4", mp4],
    ["Matroska", mkv],
  ]) {
    const done = await normaliseVideo(clip);
    check(
      `${name} is re-encoded in the sandbox`,
      done.frames >= 55 &&
        done.frames <= 65 &&
        Math.abs(done.seconds - 2) < 0.2 &&
        done.data.subarray(4, 8).toString() === "ftyp",
      `${done.frames} frames, ${done.seconds} s`,
    );
  }

  // 2. The decoder's own pixel limit holds inside the sandbox.
  const wide = await refusal(
    normaliseVideo(mp4, {
      ...DEFAULT_VIDEO_LIMITS,
      maxInputPixels: 320 * 240 - 1,
    }),
  );
  check(
    "a picture over the pixel limit is refused",
    wide?.status === 422 && wide.code === "undecodable_video",
    JSON.stringify(wide),
  );
  const edge = await normaliseVideo(mp4, {
    ...DEFAULT_VIDEO_LIMITS,
    maxInputPixels: 320 * 240,
  });
  check("a picture at the pixel limit is let in", edge.frames > 0);

  // 2b. The output is capped at the byte limit, inside the sandbox too.
  const heavy = await refusal(
    normaliseVideo(mp4, { ...DEFAULT_VIDEO_LIMITS, maxOutputBytes: 2_000 }),
  );
  check(
    "an output that reaches the byte cap is refused as too large",
    heavy?.status === 413 && heavy.code === "file_too_large",
    JSON.stringify(heavy),
  );

  // 3. What the sandbox hides and caps, read from inside it.
  const inside = (binary, args) => {
    const command = sandboxed(
      "bwrap",
      work,
      binary,
      args,
      DEFAULT_VIDEO_LIMITS.caps,
    );
    return spawnSync(command.binary, command.args, {
      encoding: "utf8",
      env: { PATH: "/usr/bin:/bin" },
    });
  };
  const own = inside("/usr/bin/ls", ["/etc"]);
  check(
    "only the library lookup files of /etc are visible",
    own.status === 0 &&
      own.stdout
        .split("\n")
        .filter(Boolean)
        .every((name) => ["alternatives", "ld.so.cache"].includes(name)),
    own.stdout.split("\n").filter(Boolean).join(",") || own.stderr.trim(),
  );
  const home = inside("/usr/bin/ls", ["/app"]);
  check(
    "the service's code is not visible",
    home.status !== 0,
    home.stderr.trim(),
  );
  const write = inside("/usr/bin/touch", ["/usr/escape"]);
  check("the system is read-only", write.status !== 0, write.stderr.trim());
  // A new network namespace still lists the kernel's unconfigured tunnel
  // devices; no real interface may be there and a connection must fail.
  const net = inside("/usr/bin/cat", ["/proc/net/dev"]);
  const interfaces = net.stdout
    .split("\n")
    .slice(2)
    .map((l) => l.split(":")[0].trim())
    .filter(Boolean);
  const reach = inside("/usr/bin/bash", ["-c", "exec 3<>/dev/tcp/1.1.1.1/80"]);
  check(
    "there is no network",
    net.status === 0 &&
      !interfaces.some((i) => /^(eth|en|wl|ww|veth)/.test(i)) &&
      reach.status !== 0 &&
      /unreachable|No route/i.test(reach.stderr),
    `${interfaces.join(",")}; connect exit ${reach.status}: ${reach.stderr.trim()}`,
  );
  const limits = inside("/usr/bin/cat", ["/proc/self/limits"]);
  check(
    "memory and CPU time are capped",
    new RegExp(
      `Max address space\\s+${DEFAULT_VIDEO_LIMITS.caps.memoryBytes}\\s+${DEFAULT_VIDEO_LIMITS.caps.memoryBytes}`,
    ).test(limits.stdout) &&
      new RegExp(
        `Max cpu time\\s+${DEFAULT_VIDEO_LIMITS.caps.cpuSeconds}\\s+${DEFAULT_VIDEO_LIMITS.caps.cpuSeconds}`,
      ).test(limits.stdout),
    limits.stdout
      .split("\n")
      .filter((l) => /address space|cpu time/.test(l))
      .join(" | "),
  );
} finally {
  rmSync(work, { recursive: true, force: true });
}
say(
  failures === 0
    ? "video sandbox: all checks passed"
    : `video sandbox: ${failures} check(s) failed`,
);
process.exit(failures === 0 ? 0 : 1);
