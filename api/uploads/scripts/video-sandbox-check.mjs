// Runs the video sandbox for real, inside the built image (make check-video-sandbox):
// a clip is normalised under bubblewrap and prlimit, and the sandbox is shown to
// confine what it claims to. Needs ffmpeg and bubblewrap and a kernel that lets a
// container create user namespaces; exits 1 on the first thing that does not hold.
import { spawnSync } from "node:child_process";
import {
  closeSync,
  mkdtempSync,
  openSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import process from "node:process";
import {
  DEFAULT_VIDEO_LIMITS,
  normaliseVideo,
  runFfmpeg,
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
  // With --expect-unavailable the container has NOT been given what bubblewrap needs
  // (Docker's default seccomp profile): the sandbox must fail closed, never run bare.
  if (process.argv.includes("--expect-unavailable")) {
    const closed = await refusal(normaliseVideo(mp4));
    check(
      "without the namespaces the clip is refused with 503, never run bare",
      closed?.status === 503 && closed.code === "service_unavailable",
      JSON.stringify(closed),
    );
    say(
      failures === 0
        ? "video sandbox: fails closed"
        : `video sandbox: ${failures} check(s) failed`,
    );
    process.exit(failures === 0 ? 0 : 1);
  }

  // 0. The container itself: no capabilities, no privilege gain, a seccomp filter, system paths still masked.
  const status = readFileSync("/proc/self/status", "utf8");
  const mounts = readFileSync("/proc/self/mountinfo", "utf8");
  check("the container holds no capabilities", /^CapEff:\s*0+$/m.test(status));
  check(
    "the container cannot gain privileges",
    /^NoNewPrivs:\s*1$/m.test(status),
  );
  check("a seccomp filter is on", /^Seccomp:\s*2$/m.test(status));
  check(
    "system paths stay masked",
    / \/proc\/kcore /.test(mounts) && / \/proc\/sys /.test(mounts),
  );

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
  // The command exactly as the service builds it, with the seccomp filter on descriptor 3
  // as the service passes it; withFilter: false is the control that shows a probe can succeed.
  const inside = (binary, args, { withFilter = true } = {}) => {
    const command = sandboxed(
      "bwrap",
      work,
      binary,
      args,
      DEFAULT_VIDEO_LIMITS.caps,
    );
    const stdio = ["ignore", "pipe", "pipe"];
    let argv = command.args;
    let fd;
    if (withFilter) {
      const file = join(work, "filter.bpf");
      writeFileSync(file, command.seccomp);
      fd = openSync(file, "r");
      stdio.push(fd);
    } else {
      const at = argv.indexOf("--seccomp");
      argv = argv.filter((_, i) => i !== at && i !== at + 1);
    }
    try {
      return spawnSync(command.binary, argv, {
        encoding: "utf8",
        env: { PATH: "/usr/bin:/bin" },
        stdio,
      });
    } finally {
      if (fd !== undefined) closeSync(fd);
    }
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
  // No procfs is mounted: the container's /proc stays masked and ffmpeg does not need one.
  const proc = inside("/usr/bin/ls", ["/proc"]);
  check("there is no /proc", proc.status !== 0, proc.stderr.trim());
  // No interface but a loopback in a new network namespace, so a connection must fail.
  const reach = inside("/usr/bin/bash", ["-c", "exec 3<>/dev/tcp/1.1.1.1/80"]);
  check(
    "there is no network",
    reach.status !== 0 && /unreachable|No route/i.test(reach.stderr),
    `connect exit ${reach.status}: ${reach.stderr.trim()}`,
  );
  // The seccomp filter on ffmpeg: what the container had to allow for bubblewrap is closed again inside.
  const denied = (result) =>
    result.status !== 0 && /not permitted/i.test(result.stderr);
  const userNs = ["--user", "true"];
  // A control's own outcome is printed, pass or fail, so a runner that cannot make or mount a namespace says which call it refused.
  const outcome = (result) =>
    `exit ${result.status}${result.stderr.trim() ? `: ${result.stderr.trim()}` : ""}`;
  const userNsControl = inside("/usr/bin/unshare", userNs, {
    withFilter: false,
  });
  check(
    "control: without the filter a process in the sandbox can make a user namespace",
    userNsControl.status === 0,
    outcome(userNsControl),
  );
  const userDenied = inside("/usr/bin/unshare", userNs);
  check(
    "unshare of a user namespace is refused inside the sandbox",
    denied(userDenied),
    userDenied.stderr.trim(),
  );
  // The calls are made directly (the call numbers are the ones for this machine, x86-64 or arm64):
  // a new user and mount namespace, then a mount of its own, which is what an exploited decoder would do.
  const arm = process.arch === "arm64";
  const CLONE = arm ? 220 : 56;
  const UNSHARE = arm ? 97 : 272;
  const MOUNT = arm ? 40 : 165;
  const NEWUSER = 0x10000000;
  const NEWNS = 0x00020000;
  // (perl's syscall wants variables, not literals, for the strings it passes on.)
  const perl = (code) => [
    "-e",
    `my ($a, $b, $c, $d) = ("none", "/usr", "tmpfs", ""); ${code}`,
  ];
  const remount = perl(
    `if (syscall(${UNSHARE}, ${NEWUSER | NEWNS}) != 0) { print STDERR "unshare: $!"; exit 3 } if (syscall(${MOUNT}, $a, $b, $c, 0, $d) != 0) { print STDERR "mount: $!"; exit 4 } exit 0`,
  );
  const remountControl = inside("/usr/bin/perl", remount, {
    withFilter: false,
  });
  check(
    "control: without the filter it can make user and mount namespaces and mount a filesystem",
    remountControl.status === 0,
    outcome(remountControl),
  );
  const remounted = inside("/usr/bin/perl", remount);
  check(
    "unshare of user and mount namespaces, and the mount after it, are refused inside the sandbox",
    remounted.status === 3 && /not permitted/i.test(remounted.stderr),
    remounted.stderr.trim(),
  );
  // Mounting without a namespace of its own is refused by the kernel as well: the filter answers first.
  const bare = inside(
    "/usr/bin/perl",
    perl(
      `if (syscall(${MOUNT}, $a, $b, $c, 0, $d) != 0) { print STDERR "mount: $!"; exit 4 } exit 0`,
    ),
  );
  check(
    "a bare mount is refused inside the sandbox",
    bare.status === 4 && /not permitted/i.test(bare.stderr),
    bare.stderr.trim(),
  );
  // The route the service itself takes (runFfmpeg hands the filter over a pipe): the same probe is refused.
  const served = sandboxed(
    "bwrap",
    work,
    "/usr/bin/unshare",
    userNs,
    DEFAULT_VIDEO_LIMITS.caps,
  );
  const viaService = await runFfmpeg(served.binary, served.args, {
    stopAtUs: 1e12,
    timeoutMs: 20_000,
    cwd: work,
    seccomp: served.seccomp,
  });
  check(
    "through the service's own runner the unshare is refused too",
    viaService.exitCode !== 0 && /not permitted/i.test(viaService.stderr),
    viaService.stderr.trim(),
  );
  // clone with CLONE_NEWUSER.
  const cloneProbe = (flags) => [
    "-e",
    `my $r = syscall(${CLONE}, ${flags}, 0, 0, 0, 0); if ($r == 0) { exit 0 } if ($r < 0) { print STDERR "clone: $!"; exit 3 } waitpid($r, 0); exit 0`,
  ];
  const NEWUSER_CHILD = 0x10000000 | 17;
  const cloneControl = inside("/usr/bin/perl", cloneProbe(NEWUSER_CHILD), {
    withFilter: false,
  });
  check(
    "control: without the filter a clone with CLONE_NEWUSER succeeds",
    cloneControl.status === 0,
    outcome(cloneControl),
  );
  const cloneDenied = inside("/usr/bin/perl", cloneProbe(NEWUSER_CHILD));
  check(
    "a clone with CLONE_NEWUSER is refused inside the sandbox",
    cloneDenied.status === 3 && /not permitted/i.test(cloneDenied.stderr),
    cloneDenied.stderr.trim(),
  );
  const forked = inside("/usr/bin/perl", cloneProbe(17));
  check(
    "a plain fork still works inside the sandbox",
    forked.status === 0,
    forked.stderr.trim(),
  );

  // prlimit lists its own limits, which are the ones it set for the program it runs.
  const limits = inside("/usr/bin/prlimit", [
    "--noheadings",
    "--output=RESOURCE,SOFT,HARD",
  ]);
  check(
    "memory and CPU time are capped",
    new RegExp(
      `AS\\s+${DEFAULT_VIDEO_LIMITS.caps.memoryBytes}\\s+${DEFAULT_VIDEO_LIMITS.caps.memoryBytes}`,
    ).test(limits.stdout) &&
      new RegExp(
        `CPU\\s+${DEFAULT_VIDEO_LIMITS.caps.cpuSeconds}\\s+${DEFAULT_VIDEO_LIMITS.caps.cpuSeconds}`,
      ).test(limits.stdout),
    limits.stdout
      .split("\n")
      .filter((l) => /^(AS|CPU)\s/.test(l))
      .join(" | ") || limits.stderr.trim(),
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
