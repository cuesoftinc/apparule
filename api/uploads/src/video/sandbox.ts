import { childFilter, SECCOMP_FD } from "./seccomp-filter";

/**
 * ffmpeg runs inside bubblewrap: no network, a read-only view of only the
 * system libraries and binaries it needs (no /etc beyond the loader cache and
 * library alternatives, no /home, /var, no /proc, the service's code or its
 * credentials), and write access to nothing but its own temporary
 * directory. A crafted clip that gets past the demuxer checks still has no
 * network to reach and no secret to read. Needs user namespaces and the five
 * calls the seccomp profile in deploy/helm/files/seccomp adds (clone, unshare,
 * mount, pivot_root, umount2); where bubblewrap cannot start, the run fails and
 * the clip is refused: it never runs bare. Once the sandbox is built,
 * bubblewrap loads a seccomp filter of its own (./seccomp-filter.ts) onto
 * ffmpeg that denies those same five calls and the other ways to make a
 * namespace or change a mount, so a decoder exploit cannot use the calls the
 * container had to allow. No procfs is mounted inside: a new
 * one cannot be mounted while the container's own /proc is masked, and ffmpeg
 * does not need one, so the container keeps its masked paths.
 * Inside it ffmpeg runs under prlimit: no more address space or CPU time than
 * the job is given, so a clip that asks for more is killed, not the service.
 */
export type SandboxMode = "bwrap" | "unsandboxed-for-tests";

export interface Command {
  binary: string;
  args: string[];
  /** A compiled seccomp filter for the runner to hand the child as file descriptor SECCOMP_FD. */
  seccomp?: Buffer;
}

export const BWRAP = "/usr/bin/bwrap";
export const PRLIMIT = "/usr/bin/prlimit";

/** What one ffmpeg run may use. */
export interface ResourceCaps {
  /** Address space, in bytes. */
  memoryBytes: number;
  /** CPU time, in seconds (all threads together). */
  cpuSeconds: number;
}

/** The environment ffmpeg and bubblewrap get: nothing from the service's. */
export const CHILD_ENV = {
  PATH: "/usr/local/bin:/usr/bin:/bin",
  LC_ALL: "C",
} as const;

export const sandboxed = (
  mode: SandboxMode,
  dir: string,
  ffmpeg: string,
  args: string[],
  caps?: ResourceCaps,
): Command => {
  if (mode === "unsandboxed-for-tests") return { binary: ffmpeg, args };
  const outside = ffmpeg.startsWith("/") && !ffmpeg.startsWith("/usr/");
  const binDir = ffmpeg.slice(0, ffmpeg.lastIndexOf("/"));
  return {
    binary: BWRAP,
    seccomp: childFilter(),
    args: [
      "--unshare-all", // network, pid, ipc, uts, user, cgroup
      "--die-with-parent",
      "--new-session",
      "--cap-drop",
      "ALL",
      "--seccomp",
      String(SECCOMP_FD),
      "--ro-bind",
      "/usr",
      "/usr",
      "--ro-bind-try",
      "/lib",
      "/lib",
      "--ro-bind-try",
      "/lib64",
      "/lib64",
      "--ro-bind-try",
      "/bin",
      "/bin",
      "--ro-bind-try",
      "/etc/ld.so.cache",
      "/etc/ld.so.cache",
      // Debian links libblas and its kin through here; without it ffmpeg does not load.
      "--ro-bind-try",
      "/etc/alternatives",
      "/etc/alternatives",
      ...(outside ? ["--ro-bind", binDir, binDir] : []),
      "--dev",
      "/dev",
      "--bind",
      dir,
      dir,
      "--chdir",
      dir,
      "--",
      ...(caps
        ? [
            PRLIMIT,
            `--as=${caps.memoryBytes}`,
            `--cpu=${caps.cpuSeconds}`,
            "--",
          ]
        : []),
      ffmpeg,
      ...args,
    ],
  };
};
