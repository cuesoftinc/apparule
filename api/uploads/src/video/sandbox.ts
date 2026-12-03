/**
 * ffmpeg runs inside bubblewrap: no network, a read-only view of only the
 * system libraries and binaries it needs (no /etc, /home, /var, the service's
 * code or its credentials), and write access to nothing but its own temporary
 * directory. A crafted clip that gets past the demuxer checks still has no
 * network to reach and no secret to read. Needs user namespaces (Cloud Run
 * second generation, or a container with them enabled); where bubblewrap
 * cannot start, the run fails and the clip is refused: it never runs bare.
 */
export type SandboxMode = "bwrap" | "unsandboxed-for-tests";

export interface Command {
  binary: string;
  args: string[];
}

export const BWRAP = "/usr/bin/bwrap";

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
): Command => {
  if (mode === "unsandboxed-for-tests") return { binary: ffmpeg, args };
  const outside = ffmpeg.startsWith("/") && !ffmpeg.startsWith("/usr/");
  const binDir = ffmpeg.slice(0, ffmpeg.lastIndexOf("/"));
  return {
    binary: BWRAP,
    args: [
      "--unshare-all", // network, pid, ipc, uts, user, cgroup
      "--die-with-parent",
      "--new-session",
      "--cap-drop",
      "ALL",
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
      ...(outside ? ["--ro-bind", binDir, binDir] : []),
      "--proc",
      "/proc",
      "--dev",
      "/dev",
      "--bind",
      dir,
      dir,
      "--chdir",
      dir,
      "--",
      ffmpeg,
      ...args,
    ],
  };
};
