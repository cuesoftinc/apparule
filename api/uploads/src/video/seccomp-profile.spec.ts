import { readFileSync } from "node:fs";
import { join } from "node:path";

interface Rule {
  names: string[];
  action: string;
  comment?: string;
  args?: unknown[];
  includes?: { caps?: string[]; arches?: string[] };
  excludes?: { caps?: string[]; arches?: string[] };
}

// api/uploads/src/video -> the repository root.
const PROFILE = join(
  __dirname,
  "..",
  "..",
  "..",
  "..",
  "deploy",
  "helm",
  "files",
  "seccomp",
  "apparule-uploads-bwrap.json",
);
const profile = JSON.parse(readFileSync(PROFILE, "utf8")) as {
  defaultAction: string;
  syscalls: Rule[];
};

// What bubblewrap needs to start (each proven needed in the built image).
const BWRAP = ["clone", "mount", "pivot_root", "umount2", "unshare"];
const added = profile.syscalls.filter((rule) =>
  rule.comment?.startsWith("Added to Docker's default profile"),
);

// Calls the container must never get, however the sandbox is loosened.
const NEVER = [
  "setns",
  "sethostname",
  "setdomainname",
  "bpf",
  "perf_event_open",
  "keyctl",
  "add_key",
  "request_key",
  "kexec_load",
  "kexec_file_load",
  "init_module",
  "finit_module",
  "delete_module",
  "reboot",
  "swapon",
  "swapoff",
  "open_by_handle_at",
  "mount_setattr",
  "move_mount",
  "open_tree",
  "fsopen",
  "fsmount",
  "fspick",
  "chroot",
];

describe("the uploads seccomp profile", () => {
  it("denies by default", () => {
    expect(profile.defaultAction).toBe("SCMP_ACT_ERRNO");
  });

  it("adds exactly clone, mount, pivot_root, umount2 and unshare, with no condition", () => {
    expect(added).toHaveLength(1);
    expect([...added[0].names].sort()).toEqual(BWRAP);
    expect(added[0].action).toBe("SCMP_ACT_ALLOW");
    expect(added[0].args).toBeUndefined();
    expect(added[0].includes).toBeUndefined();
    expect(added[0].excludes).toBeUndefined();
  });

  it("allows nothing without a capability that Docker's default profile does not", () => {
    const unconditional = new Set(
      profile.syscalls
        .filter(
          (rule) =>
            rule.action === "SCMP_ACT_ALLOW" &&
            rule.includes?.caps === undefined,
        )
        .flatMap((rule) => rule.names),
    );
    for (const name of NEVER) expect(unconditional.has(name)).toBe(false);
  });

  it("is the same file the chart and compose ship (valid JSON with the Docker default's shape)", () => {
    expect(profile.syscalls.length).toBeGreaterThan(50);
    expect(profile.syscalls.every((rule) => Array.isArray(rule.names))).toBe(
      true,
    );
  });
});
