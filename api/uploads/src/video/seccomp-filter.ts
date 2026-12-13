/**
 * The seccomp filter bubblewrap puts on ffmpeg (`--seccomp`), built here as a
 * classic BPF program so no compiler, libseccomp or binary file is needed. It
 * is loaded after bubblewrap has finished building the sandbox, so it only
 * has to stop what ffmpeg could do next: make a namespace of its own (unshare,
 * setns, a clone with a CLONE_NEW* flag) or rearrange the mounts (mount,
 * umount2, pivot_root, chroot and the new mount API). Everything else is let
 * through to the container's own profile, which still applies underneath.
 * clone3 passes its flags in memory a filter cannot read, so it answers
 * "not implemented" and glibc falls back to clone, which is checked.
 * A call from any other architecture (32-bit or x32) is denied outright.
 *
 * bubblewrap's `--disable-userns` is not used: it writes
 * /proc/sys/user/max_user_namespaces, which the container keeps read-only
 * (proved in the built image: "cannot open /proc/sys/user/max_user_namespaces:
 * Read-only file system"); this filter closes the same door.
 */
export const SECCOMP_FD = 3;

const ALLOW = 0x7fff0000;
const KILL_PROCESS = 0x80000000;
const ERRNO = 0x00050000;
const EPERM = 1;
const ENOSYS = 38;

// What a clone may not ask for: the seven CLONE_NEW* flags a clone call takes
// (NEWNS, NEWCGROUP, NEWUTS, NEWIPC, NEWUSER, NEWPID, NEWNET), as in Docker's profile.
export const NAMESPACE_FLAGS = 0x7e020000;
const X32_BIT = 0x40000000;

interface Arch {
  /** AUDIT_ARCH_* of the architecture the filter is for. */
  audit: number;
  /** Whether a second ABI shares the architecture (x32 numbers carry a high bit). */
  x32: boolean;
  clone: number;
  clone3: number;
  /** Denied with EPERM. */
  denied: Record<string, number>;
}

const MOUNT_API = {
  open_tree: 428,
  move_mount: 429,
  fsopen: 430,
  fsconfig: 431,
  fsmount: 432,
  fspick: 433,
  mount_setattr: 442,
};

/** Syscall numbers, from the kernel's tables (x86-64 and the generic table arm64 uses). */
export const ARCHES: Record<string, Arch> = {
  x64: {
    audit: 0xc000003e,
    x32: true,
    clone: 56,
    clone3: 435,
    denied: {
      unshare: 272,
      setns: 308,
      mount: 165,
      umount2: 166,
      pivot_root: 155,
      chroot: 161,
      ...MOUNT_API,
    },
  },
  arm64: {
    audit: 0xc00000b7,
    x32: false,
    clone: 220,
    clone3: 435,
    denied: {
      unshare: 97,
      setns: 268,
      mount: 40,
      umount2: 39,
      pivot_root: 41,
      chroot: 51,
      ...MOUNT_API,
    },
  },
};

// Classic BPF opcodes.
const LD_W_ABS = 0x20;
const JEQ_K = 0x15;
const JGE_K = 0x35;
const JSET_K = 0x45;
const RET_K = 0x06;
// struct seccomp_data: nr at 0, arch at 4, args from 16 (little endian: the low word first).
const NR = 0;
const ARCH = 4;
const ARG0 = 16;

type Target = "next" | string;
interface Instruction {
  label?: string;
  code: number;
  k: number;
  jt?: Target;
  jf?: Target;
}

const assemble = (program: Instruction[]): Buffer => {
  const at = new Map<string, number>();
  program.forEach((ins, index) => ins.label && at.set(ins.label, index));
  const out = Buffer.alloc(program.length * 8);
  program.forEach((ins, index) => {
    const jump = (target: Target = "next"): number => {
      if (target === "next") return 0;
      const to = at.get(target);
      if (to === undefined || to <= index)
        throw new Error(`seccomp filter: bad jump to ${target}`);
      const offset = to - index - 1;
      if (offset > 255) throw new Error("seccomp filter: jump too far");
      return offset;
    };
    out.writeUInt16LE(ins.code, index * 8);
    out.writeUInt8(jump(ins.jt), index * 8 + 2);
    out.writeUInt8(jump(ins.jf), index * 8 + 3);
    out.writeUInt32LE(ins.k >>> 0, index * 8 + 4);
  });
  return out;
};

/** The filter for `arch` (Node's process.arch); an architecture without a table throws, and the sandbox is then unavailable. */
export const childFilter = (arch: string = process.arch): Buffer => {
  const table = ARCHES[arch];
  if (!table) throw new Error(`no seccomp filter for ${arch}`);
  const program: Instruction[] = [
    { code: LD_W_ABS, k: ARCH },
    { code: JEQ_K, k: table.audit, jf: "kill" },
    { code: LD_W_ABS, k: NR },
    ...(table.x32
      ? [{ code: JGE_K, k: X32_BIT, jt: "deny" } as Instruction]
      : []),
    ...Object.values(table.denied).map((nr): Instruction => ({
      code: JEQ_K,
      k: nr,
      jt: "deny",
    })),
    { code: JEQ_K, k: table.clone3, jt: "nosys" },
    { code: JEQ_K, k: table.clone, jf: "allow" },
    { code: LD_W_ABS, k: ARG0 },
    { code: JSET_K, k: NAMESPACE_FLAGS, jt: "deny", jf: "allow" },
    { label: "allow", code: RET_K, k: ALLOW },
    { label: "deny", code: RET_K, k: ERRNO | EPERM },
    { label: "nosys", code: RET_K, k: ERRNO | ENOSYS },
    { label: "kill", code: RET_K, k: KILL_PROCESS },
  ];
  return assemble(program);
};
