import {
  ARCHES,
  childFilter,
  NAMESPACE_FLAGS,
  SECCOMP_FD,
} from "./seccomp-filter";

const ALLOW = 0x7fff0000;
const EPERM = 0x00050001;
const ENOSYS = 0x00050026;
const KILL = 0x80000000;
const X32 = 0x40000000;

/** Runs a classic BPF program on one syscall: what the kernel would answer. */
const verdict = (
  program: Buffer,
  call: { nr: number; arch: number; args?: number[] },
): number => {
  const word = (offset: number): number => {
    if (offset === 0) return call.nr;
    if (offset === 4) return call.arch;
    const arg = (call.args ?? [])[(offset - 16) / 8] ?? 0;
    return arg >>> 0; // the low word of the 64-bit argument
  };
  let a = 0;
  let pc = 0;
  for (let steps = 0; steps < 1000; steps += 1) {
    const code = program.readUInt16LE(pc * 8);
    const jt = program.readUInt8(pc * 8 + 2);
    const jf = program.readUInt8(pc * 8 + 3);
    const k = program.readUInt32LE(pc * 8 + 4);
    pc += 1;
    switch (code) {
      case 0x20:
        a = word(k);
        break;
      case 0x15:
        pc += a === k ? jt : jf;
        break;
      case 0x35:
        pc += a >= k ? jt : jf;
        break;
      case 0x45:
        pc += (a & k) !== 0 ? jt : jf;
        break;
      case 0x06:
        return k;
      default:
        throw new Error(
          `opcode ${code.toString(16)} is not one the filter uses`,
        );
    }
  }
  throw new Error("the filter did not return");
};

// What a thread, a fork and a vfork ask clone for.
const THREAD = 0x003d0f00; // VM|FS|FILES|SIGHAND|THREAD|SYSVSEM|SETTLS|PARENT_SETTID|CHILD_CLEARTID
const FORK = 17; // SIGCHLD
const VFORK = 0x4111; // VM|VFORK|SIGCHLD
const NEW = {
  NEWNS: 0x00020000,
  NEWCGROUP: 0x02000000,
  NEWUTS: 0x04000000,
  NEWIPC: 0x08000000,
  NEWUSER: 0x10000000,
  NEWPID: 0x20000000,
  NEWNET: 0x40000000,
};

describe.each(Object.entries(ARCHES))(
  "seccomp filter for %s",
  (name, table) => {
    const program = childFilter(name);
    const run = (nr: number, args?: number[], arch = table.audit) =>
      verdict(program, { nr, arch, args });

    it("is whole instructions", () => {
      expect(program.length % 8).toBe(0);
      expect(program.length / 8).toBeLessThan(4096);
    });

    it.each(Object.entries(table.denied))(
      "refuses %s with EPERM",
      (_call, nr) => {
        expect(run(nr)).toBe(EPERM);
        expect(run(nr, [1, 2, 3, 4, 5, 6])).toBe(EPERM);
      },
    );

    it("makes clone3 answer not implemented, so the C library falls back to clone", () => {
      expect(run(table.clone3)).toBe(ENOSYS);
    });

    it("lets a thread, a fork and a vfork through clone", () => {
      for (const flags of [THREAD, FORK, VFORK])
        expect(run(table.clone, [flags])).toBe(ALLOW);
    });

    it.each(Object.entries(NEW))(
      "refuses clone with CLONE_%s",
      (_flag, bit) => {
        expect(run(table.clone, [bit])).toBe(EPERM);
        expect(run(table.clone, [THREAD | bit])).toBe(EPERM);
        expect(run(table.clone, [FORK | bit])).toBe(EPERM);
      },
    );

    it("covers exactly the seven namespace flags a clone takes", () => {
      expect(Object.values(NEW).reduce((all, bit) => all | bit, 0)).toBe(
        NAMESPACE_FLAGS,
      );
    });

    it("reads only the flags, never the 32 bits above them", () => {
      // The high word of arg0 is ignored by the kernel's flag test too.
      expect(run(table.clone, [FORK, 0xffffffff])).toBe(ALLOW);
    });

    it("lets every call ffmpeg makes pass to the container's own profile", () => {
      // read, write, openat, mmap, munmap, futex, execve, exit_group, nanosleep numbers differ
      // by arch; any number that is not in the table must be allowed.
      const named = new Set([
        ...Object.values(table.denied),
        table.clone,
        table.clone3,
      ]);
      let tried = 0;
      for (let nr = 0; nr < 500; nr += 1) {
        if (named.has(nr)) continue;
        expect(run(nr)).toBe(ALLOW);
        tried += 1;
      }
      expect(tried).toBeGreaterThan(450);
    });

    it("kills a call from any other architecture", () => {
      for (const other of [
        0x40000003,
        0xc00000b7 ^ 0xc000003e ^ table.audit,
        0,
      ]) {
        expect(run(table.denied.mount, undefined, other)).toBe(KILL);
        expect(run(1, undefined, other)).toBe(KILL);
      }
    });

    it("refuses the x32 ABI's numbers, which are the same calls with a high bit", () => {
      if (!table.x32) return;
      for (const nr of Object.values(table.denied))
        expect(run(nr | X32)).toBe(EPERM);
      expect(run(X32)).toBe(EPERM);
    });
  },
);

describe("childFilter", () => {
  it("refuses the x32 ABI's numbers on x86-64, which are the same calls with a high bit", () => {
    const x64 = ARCHES.x64;
    expect(x64.audit).toBe(0xc000003e);
    for (const nr of Object.values(x64.denied))
      expect(
        verdict(childFilter("x64"), { nr: nr | X32, arch: x64.audit }),
      ).toBe(EPERM);
    expect(verdict(childFilter("x64"), { nr: X32, arch: x64.audit })).toBe(
      EPERM,
    );
  });

  it("lets a call with that high bit through on arm64, where it is just another number", () => {
    expect(
      verdict(childFilter("arm64"), { nr: X32, arch: ARCHES.arm64.audit }),
    ).toBe(ALLOW);
  });

  it("throws for an architecture it has no table for", () => {
    expect(() => childFilter("riscv64")).toThrow(/no seccomp filter/);
  });

  it("names the mount, namespace and root calls the sandbox must not leave to ffmpeg", () => {
    for (const table of Object.values(ARCHES))
      expect(Object.keys(table.denied).sort()).toEqual(
        [
          "chroot",
          "fsconfig",
          "fsmount",
          "fsopen",
          "fspick",
          "mount",
          "mount_setattr",
          "move_mount",
          "open_tree",
          "pivot_root",
          "setns",
          "umount2",
          "unshare",
        ].sort(),
      );
  });

  it("hands the filter over on descriptor 3, after stdin, stdout and stderr", () => {
    expect(SECCOMP_FD).toBe(3);
  });
});
