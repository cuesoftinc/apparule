import { mkdtemp, realpath, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { ApiError } from "../errors/api-error";
import {
  type ClipEdit,
  DEFAULT_VIDEO_LIMITS,
  REEL_VIDEO_LIMITS,
  type FfmpegResult,
  normaliseVideo,
  type RunFfmpeg,
  runFfmpeg,
  type VideoLimits,
} from "./normalise-video";
import { childFilter, SECCOMP_FD } from "./seccomp-filter";

const CLIP = Buffer.concat([
  Buffer.from([0, 0, 0, 0x18]),
  Buffer.from("ftypisom"),
  Buffer.alloc(32),
]);
const WEBM = Buffer.concat([
  Buffer.from([0x1a, 0x45, 0xdf, 0xa3, 0x9f, 0x42, 0x86, 0x81, 0x01]),
  Buffer.from("webm"),
  Buffer.alloc(32),
]);
/** Runs the module as it would in unit tests: no real sandbox, no real ffmpeg. */
const BARE: VideoLimits = {
  ...DEFAULT_VIDEO_LIMITS,
  sandbox: "unsandboxed-for-tests",
};

const ok = (over: Partial<FfmpegResult> = {}): FfmpegResult => ({
  exitCode: 0,
  stderr: "",
  outTimeUs: 6_000_000,
  frames: 180,
  stopped: null,
  ...over,
});

/** Plays ffmpeg: the encode writes the output file, the poster pass writes the still, the decode only reports. */
const fake = (
  encode: FfmpegResult,
  decode: FfmpegResult,
  calls: string[][] = [],
): RunFfmpeg => {
  return async (_binary, args) => {
    calls.push(args);
    const out = args[args.length - 1];
    if (out.endsWith("out.mp4")) {
      await writeFile(out, Buffer.from("normalised"));
      return encode;
    }
    if (out.endsWith("silent.mp4")) {
      await writeFile(out, Buffer.from("video only"));
      return ok();
    }
    if (out.endsWith("poster.jpg")) {
      await writeFile(out, Buffer.from("still"));
      return ok();
    }
    return decode;
  };
};

const refusal = async (promise: Promise<unknown>) => {
  const error = await promise.then(
    () => null,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(ApiError);
  const apiError = error as ApiError;
  return {
    status: apiError.getStatus(),
    code: (apiError.getResponse() as { error: { code: string } }).error.code,
  };
};

describe("normaliseVideo", () => {
  it("never makes a clip the gate's decode budget would refuse", () => {
    // api/moderation: VIDEO_MAX_DECODED_PIXELS (6 Gpx) and VIDEO_MAX_PIXELS (1920 x 1080).
    const { maxSeconds, fps, maxEdge } = DEFAULT_VIDEO_LIMITS;
    expect(maxSeconds * fps * maxEdge * maxEdge).toBeLessThanOrEqual(
      6_000_000_000,
    );
    expect(maxEdge * maxEdge).toBeLessThanOrEqual(1920 * 1080);
    // A Reel's clip is up to 1080p: bounded on both sides, so even a square one fits the gate.
    const reel = REEL_VIDEO_LIMITS;
    const short = reel.maxShortEdge ?? reel.maxEdge;
    expect(
      reel.maxSeconds * reel.fps * reel.maxEdge * short,
    ).toBeLessThanOrEqual(6_000_000_000);
    expect(reel.maxEdge * short).toBeLessThanOrEqual(1920 * 1080);
  });

  it("encodes a served clip to be watched and a Reel's clip as the ladder's source", async () => {
    const served: string[][] = [];
    await normaliseVideo(
      CLIP,
      DEFAULT_VIDEO_LIMITS,
      fake(ok(), ok({ outTimeUs: 5_900_000, frames: 177 }), served),
    );
    const story = served[0].join(" ");
    expect(story).toContain(
      "-preset medium -crf 26 -maxrate 2500k -bufsize 5000k -profile:v high -g 60",
    );
    expect(story).toContain("min(1280,iw)");
    expect(story).toContain("-movflags +faststart");

    const reel: string[][] = [];
    await normaliseVideo(
      CLIP,
      REEL_VIDEO_LIMITS,
      fake(ok(), ok({ outTimeUs: 5_900_000, frames: 177 }), reel),
    );
    const source = reel[0].join(" ");
    expect(source).toContain(
      "-preset veryfast -crf 18 -maxrate 12000k -bufsize 24000k -profile:v high",
    );
    expect(source).toContain(
      "scale='if(gte(iw,ih),min(1920,iw),min(1080,iw))':'if(gte(iw,ih),min(1080,ih),min(1920,ih))'",
    );
  });

  it("re-encodes to one bounded video stream and counts the length on the output", async () => {
    const calls: string[][] = [];
    const out = await normaliseVideo(
      CLIP,
      DEFAULT_VIDEO_LIMITS,
      fake(ok(), ok({ outTimeUs: 5_900_000, frames: 177 }), calls),
    );
    expect(out).toEqual({
      data: Buffer.from("normalised"),
      silent: Buffer.from("video only"),
      poster: Buffer.from("still"),
      seconds: 5.9,
      frames: 177,
    });
    const [encode, copy, decode, still] = calls;
    expect(encode.join(" ")).toContain("-c:v libx264");
    expect(still.join(" ")).toContain("-frames:v 1");
    expect(still.slice(-3)).toEqual([
      "-f",
      "mjpeg",
      expect.stringMatching(/poster\.jpg$/),
    ]);
    // Video at a constant rate, the original audio kept as AAC when there is one, metadata and extra streams dropped.
    expect(encode).toEqual(
      expect.arrayContaining(["-sn", "-dn", "-map", "0:v:0", "0:a:0?"]),
    );
    expect(encode).not.toContain("-an");
    expect(encode.join(" ")).toContain("-c:a aac -b:a 96k -ac 2");
    expect(encode.join(" ")).toContain("-map_metadata -1");
    expect(encode.join(" ")).toContain("-map_chapters -1");
    expect(encode.join(" ")).toContain("fps=30");
    expect(encode.join(" ")).toContain("min(1280,iw)");
    // The second pass decodes what will be handed over, to a null sink.
    expect(decode.slice(-3)).toEqual(["-f", "null", "-"]);
    expect(decode.join(" ")).toContain("silent.mp4");
    // The gate's copy is the video stream as it is, alone in its file.
    expect(copy).toEqual(
      expect.arrayContaining(["-map", "0:v:0", "-c", "copy", "-sn", "-dn"]),
    );
    expect(copy.join(" ")).toContain("out.mp4");
    expect(copy).not.toContain("0:a:0?");
    expect(copy[copy.length - 1]).toMatch(/silent\.mp4$/);
  });

  describe("what the person kept and chose", () => {
    const edited = async (edit: ClipEdit, seconds = 5.9) => {
      const calls: string[][] = [];
      await normaliseVideo(
        CLIP,
        DEFAULT_VIDEO_LIMITS,
        fake(ok(), ok({ outTimeUs: seconds * 1e6, frames: 100 }), calls),
        edit,
      );
      return calls;
    };

    it("cuts the kept part from the source before decoding and limits its length", async () => {
      const [encode] = await edited({ start: 12.5, end: 30 });
      expect(encode.join(" ")).toContain("-ss 12.500 -max_pixels");
      expect(encode.indexOf("-ss")).toBeLessThan(encode.indexOf("-i"));
      expect(encode.join(" ")).toContain("-t 17.500 -map 0:v:0");
      expect(encode.indexOf("-t")).toBeGreaterThan(encode.indexOf("-i"));
    });

    it("adds neither option when nothing was trimmed", async () => {
      const [encode] = await edited({});
      expect(encode).not.toContain("-ss");
      expect(encode).not.toContain("-t");
    });

    it("takes the poster at the chosen cover, kept inside the clip", async () => {
      const [, , , still] = await edited({ cover: 3.25 });
      expect(still.join(" ")).toContain("-ss 3.25 ");
      const [, , , last] = await edited({ cover: 99 });
      expect(last.join(" ")).toContain("-ss 5.8 ");
    });

    it("keeps the poster about a second in when no cover was chosen", async () => {
      const [, , , still] = await edited({});
      expect(still.join(" ")).toContain("-ss 1 ");
    });

    it("refuses a kept part longer than the limit, or too short, or not a range", async () => {
      expect(await refusal(edited({ start: 0, end: 121 }))).toEqual({
        status: 422,
        code: "video_too_long",
      });
      for (const edit of [
        { start: 4, end: 4.2 },
        { start: 9, end: 3 },
        { start: -1, end: 5 },
        { start: Number.NaN },
        { cover: -2 },
      ])
        expect(await refusal(edited(edit))).toEqual({
          status: 422,
          code: "invalid_clip_edit",
        });
    });
  });

  it("refuses a clip past the limit while it is still being encoded", async () => {
    const calls: string[][] = [];
    await expect(
      refusal(
        normaliseVideo(
          CLIP,
          DEFAULT_VIDEO_LIMITS,
          fake(ok({ stopped: "limit", outTimeUs: 120_000_001 }), ok(), calls),
        ),
      ),
    ).resolves.toEqual({ status: 422, code: "video_too_long" });
    expect(calls).toHaveLength(1);
  });

  it("caps what ffmpeg may write at the gate's limit and refuses an output that reaches it", async () => {
    const calls: string[][] = [];
    const limits = { ...DEFAULT_VIDEO_LIMITS, maxOutputBytes: 10 };
    // "normalised" is exactly 10 bytes: the size ffmpeg stops at.
    await expect(
      refusal(normaliseVideo(CLIP, limits, fake(ok(), ok(), calls))),
    ).resolves.toEqual({ status: 413, code: "file_too_large" });
    expect(calls).toHaveLength(1); // the output is never decoded, read or handed on
    expect(calls[0].join(" ")).toContain("-fs 10");
    // one byte under the cap is let through
    await expect(
      normaliseVideo(CLIP, { ...limits, maxOutputBytes: 11 }, fake(ok(), ok())),
    ).resolves.toMatchObject({ data: Buffer.from("normalised") });
  });

  it("matches the gate's own byte limit", () => {
    // api/moderation: MAX_VIDEO_BYTES.
    expect(DEFAULT_VIDEO_LIMITS.maxOutputBytes).toBe(100 * 1024 * 1024);
  });

  it("refuses an output that decodes longer than the limit, whatever the header said", async () => {
    await expect(
      refusal(
        normaliseVideo(
          CLIP,
          { ...DEFAULT_VIDEO_LIMITS, maxSeconds: 5 },
          fake(ok(), ok({ outTimeUs: 6_000_000 })),
        ),
      ),
    ).resolves.toEqual({ status: 422, code: "video_too_long" });
  });

  it("refuses an output whose decode runs past the limit before it ends", async () => {
    await expect(
      refusal(
        normaliseVideo(
          CLIP,
          DEFAULT_VIDEO_LIMITS,
          fake(ok(), ok({ stopped: "limit", outTimeUs: 120_000_001 })),
        ),
      ),
    ).resolves.toEqual({ status: 422, code: "video_too_long" });
  });

  it.each([
    ["a non-zero exit", ok({ exitCode: 1 })],
    ["a decode error on stderr", ok({ stderr: "Invalid data found" })],
    ["a timeout", ok({ stopped: "timeout" })],
    ["no frames", ok({ frames: 0 })],
  ])("fails closed on %s while encoding", async (_name, encode) => {
    await expect(
      refusal(normaliseVideo(CLIP, undefined, fake(encode, ok()))),
    ).resolves.toEqual({ status: 422, code: "undecodable_video" });
  });

  it.each([
    ["an error while decoding the output", ok({ stderr: "corrupt frame" })],
    ["a truncated decode", ok({ exitCode: null })],
    ["no frames", ok({ frames: 0 })],
  ])("fails closed on %s when it checks the output", async (_name, decode) => {
    await expect(
      refusal(normaliseVideo(CLIP, undefined, fake(ok(), decode))),
    ).resolves.toEqual({ status: 422, code: "undecodable_video" });
  });

  it("refuses when ffmpeg cannot run at all", async () => {
    const missing: RunFfmpeg = async () => {
      throw new Error("spawn ffmpeg ENOENT");
    };
    await expect(
      refusal(normaliseVideo(CLIP, undefined, missing)),
    ).resolves.toEqual({ status: 422, code: "undecodable_video" });
  });

  it("leaves nothing behind in the temp directory", async () => {
    let dir = "";
    const run: RunFfmpeg = async (_b, args) => {
      dir = args[args.indexOf("-i") + 1].replace(/\/in\.bin$/, "");
      throw new Error("boom");
    };
    await refusal(normaliseVideo(CLIP, undefined, run));
    const { existsSync } = await import("node:fs");
    expect(dir).toContain("apparule-video-");
    expect(existsSync(dir)).toBe(false);
  });

  describe("what ffmpeg may touch", () => {
    const argsOf = async (input: Buffer, limits: VideoLimits = BARE) => {
      const calls: string[][] = [];
      await normaliseVideo(input, limits, fake(ok(), ok(), calls));
      return calls;
    };
    const run = (args: string[], from: string, to: string) => {
      const i = args.indexOf(from);
      return args.slice(i, i + to.split(" ").length + 1).join(" ");
    };

    it.each([
      ["a playlist", "#EXTM3U\n#EXTINF:1,\nfile:///etc/hosts\n"],
      ["a concat list", "ffconcat version 1.0\nfile '/etc/passwd'\n"],
      ["an AVI", "RIFF\x00\x00\x00\x00AVI LIST"],
      ["a HEIC still", "\x00\x00\x00\x18ftypheic\x00\x00\x00\x00"],
      ["an image", "\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00"],
      [
        "a Matroska file of another document type",
        "\x1a\x45\xdf\xa3\x9f\x42\x86\x81\x01doctype-unknown.....",
      ],
      ["a few bytes", "ftyp"],
      ["nothing", ""],
    ])("refuses %s before anything runs", async (_name, text) => {
      const calls: string[][] = [];
      await expect(
        refusal(
          normaliseVideo(
            Buffer.from(text, "latin1"),
            BARE,
            fake(ok(), ok(), calls),
          ),
        ),
      ).resolves.toEqual({ status: 415, code: "unsupported_type" });
      expect(calls).toHaveLength(0);
    });

    it("forces the demuxer from the magic bytes and allows only local files, on both passes and the output", async () => {
      const [encode, , decode] = await argsOf(CLIP);
      expect(
        run(encode, "-protocol_whitelist", "-protocol_whitelist file -f mov"),
      ).toBe("-protocol_whitelist file -f mov -i");
      expect(encode.indexOf("-f")).toBeLessThan(encode.indexOf("-i"));
      // The output side names its muxer and protocol too.
      expect(encode.slice(-5)).toEqual([
        "-protocol_whitelist",
        "file",
        "-f",
        "mp4",
        expect.stringMatching(/out\.mp4$/),
      ]);
      expect(decode.join(" ")).toContain("-protocol_whitelist file -f mov -i");
      const [webm] = await argsOf(WEBM);
      expect(webm.join(" ")).toContain(
        "-protocol_whitelist file -f matroska -i",
      );
    });

    it("never lets ffmpeg probe the format: every -i is preceded by -f", async () => {
      for (const input of [CLIP, WEBM]) {
        for (const args of await argsOf(input)) {
          const inputs = args.flatMap((a, i) => (a === "-i" ? [i] : []));
          expect(inputs).toHaveLength(1);
          expect(args[inputs[0] - 2]).toBe("-f");
        }
      }
    });

    it("runs ffmpeg in bubblewrap: no network, a read-only system, write access to its own directory only", async () => {
      const seen: Array<{
        binary: string;
        args: string[];
        cwd: string;
        seccomp?: Buffer;
      }> = [];
      const spy: RunFfmpeg = async (binary, args, opts) => {
        seen.push({ binary, args, cwd: opts.cwd, seccomp: opts.seccomp });
        const out = args[args.length - 1];
        if (/(out|silent)\.mp4$|poster\.jpg$/.test(out))
          await writeFile(out, Buffer.from("normalised"));
        return ok();
      };
      await normaliseVideo(CLIP, DEFAULT_VIDEO_LIMITS, spy);
      expect(seen).toHaveLength(4);
      for (const { binary, args, cwd, seccomp } of seen) {
        expect(binary).toBe("/usr/bin/bwrap");
        expect(args).toContain("--unshare-all");
        // ffmpeg gets a seccomp filter of its own, read from the descriptor the runner passes.
        expect(args.slice(args.indexOf("--seccomp"))[1]).toBe(
          String(SECCOMP_FD),
        );
        expect(seccomp).toEqual(childFilter());
        expect(seccomp!.length).toBeGreaterThan(0);
        expect(args).not.toContain("--share-net");
        expect(args).toEqual(
          expect.arrayContaining([
            "--die-with-parent",
            "--new-session",
            "--cap-drop",
            "ALL",
          ]),
        );
        expect(args.join(" ")).toContain("--ro-bind /usr /usr");
        // No procfs: a new one cannot be mounted under the container's masked /proc, and ffmpeg does not need one.
        expect(args).not.toContain("--proc");
        // The only writable mount is the job's own directory, and it is where ffmpeg starts.
        const writable = args.flatMap((a, i) =>
          a === "--bind" ? [args.slice(i + 1, i + 3)] : [],
        );
        expect(writable).toEqual([[cwd, cwd]]);
        expect(args.join(" ")).toContain(`--chdir ${cwd}`);
        // No view of the rest of the host: not the root, not /etc beyond the loader cache, not /home or /var.
        expect(args.join(" ")).not.toMatch(/--(ro-)?bind(-try)? \/ \//);
        const mounts = args.flatMap((a, i) =>
          /^--(ro-)?bind(-try)?$/.test(a) ? [args[i + 1]] : [],
        );
        expect(mounts.filter((m) => m !== cwd).sort()).toEqual([
          "/bin",
          "/etc/alternatives",
          "/etc/ld.so.cache",
          "/lib",
          "/lib64",
          "/usr",
        ]);
        // ffmpeg itself comes after "--", under prlimit, with its own arguments untouched.
        const at = args.indexOf("--");
        expect(args.slice(at + 1, at + 5)).toEqual([
          "/usr/bin/prlimit",
          `--as=${4 * 1024 ** 3}`,
          "--cpu=300",
          "--",
        ]);
        expect(args[at + 5]).toBe("ffmpeg");
        expect(args.slice(at + 6)).toContain("-protocol_whitelist");
      }
    });

    it("mounts an ffmpeg that lives outside /usr, and only its folder", async () => {
      const seen: string[][] = [];
      const spy: RunFfmpeg = async (_b, args) => {
        seen.push(args);
        const out = args[args.length - 1];
        if (/(out|silent)\.mp4$|poster\.jpg$/.test(out))
          await writeFile(out, Buffer.from("x"));
        return ok();
      };
      await normaliseVideo(
        CLIP,
        { ...DEFAULT_VIDEO_LIMITS, ffmpeg: "/opt/ffmpeg/bin/ffmpeg" },
        spy,
      );
      expect(seen[0].join(" ")).toContain(
        "--ro-bind /opt/ffmpeg/bin /opt/ffmpeg/bin",
      );
      expect(seen[0]).toContain("/opt/ffmpeg/bin/ffmpeg");
    });

    it("tells the decoder its pixel limit on every input, so a picture size the header never named is refused", async () => {
      for (const input of [CLIP, WEBM]) {
        const [first, , second] = await argsOf(input);
        for (const [args, pixels] of [
          [first, 7680 * 4320],
          [second, 2 * 1280 * 1280],
        ] as const) {
          const at = args.indexOf("-max_pixels");
          expect(at).toBeGreaterThan(-1);
          expect(args[at + 1]).toBe(String(pixels));
          expect(at).toBeLessThan(args.indexOf("-i"));
        }
      }
      const [encode] = await argsOf(CLIP, { ...BARE, maxInputPixels: 1234 });
      expect(encode[encode.indexOf("-max_pixels") + 1]).toBe("1234");
    });

    it("forbids data references out of an MP4 or MOV, and passes that option to no other demuxer", async () => {
      for (const args of await argsOf(CLIP)) {
        const at = args.indexOf("-enable_drefs");
        expect(args.slice(at, at + 2)).toEqual(["-enable_drefs", "0"]);
        expect(at).toBeLessThan(args.indexOf("-i"));
      }
      // The Matroska source is read first; the second pass reads our own MP4.
      const [matroska, ours] = await argsOf(WEBM);
      expect(matroska).not.toContain("-enable_drefs");
      expect(ours).toContain("-enable_drefs");
    });

    it("caps ffmpeg's memory and CPU inside the sandbox, and only there", async () => {
      const seen: Array<{ binary: string; args: string[] }> = [];
      const spy: RunFfmpeg = async (binary, args) => {
        seen.push({ binary, args });
        const out = args[args.length - 1];
        if (/(out|silent)\.mp4$|poster\.jpg$/.test(out))
          await writeFile(out, Buffer.from("x"));
        return ok();
      };
      const caps = { memoryBytes: 1_000_000_000, cpuSeconds: 7 };
      await normaliseVideo(CLIP, { ...DEFAULT_VIDEO_LIMITS, caps }, spy);
      for (const { args } of seen)
        expect(args.join(" ")).toContain(
          "/usr/bin/prlimit --as=1000000000 --cpu=7 -- ffmpeg",
        );
      seen.length = 0;
      await normaliseVideo(CLIP, { ...BARE, caps }, spy);
      expect(seen.map((s) => s.binary)).toEqual([
        "ffmpeg",
        "ffmpeg",
        "ffmpeg",
        "ffmpeg",
      ]);
      expect(seen[0].args.join(" ")).not.toContain("prlimit");
    });

    it("runs ffmpeg bare only when told it is a test", async () => {
      const binaries: string[] = [];
      const filters: Array<Buffer | undefined> = [];
      const spy: RunFfmpeg = async (binary, args, opts) => {
        binaries.push(binary);
        filters.push(opts.seccomp);
        const out = args[args.length - 1];
        if (/(out|silent)\.mp4$|poster\.jpg$/.test(out))
          await writeFile(out, Buffer.from("x"));
        return ok();
      };
      await normaliseVideo(CLIP, BARE, spy);
      expect(binaries).toEqual(["ffmpeg", "ffmpeg", "ffmpeg", "ffmpeg"]);
      expect(filters).toEqual([undefined, undefined, undefined]);
    });

    it("answers 503 and runs nothing when this machine's architecture has no seccomp filter", async () => {
      const ran: string[] = [];
      const spy: RunFfmpeg = async (binary) => {
        ran.push(binary);
        return ok();
      };
      const arch = Object.getOwnPropertyDescriptor(process, "arch")!;
      Object.defineProperty(process, "arch", { value: "riscv64" });
      try {
        await expect(
          refusal(normaliseVideo(CLIP, DEFAULT_VIDEO_LIMITS, spy)),
        ).resolves.toEqual({ status: 503, code: "service_unavailable" });
      } finally {
        Object.defineProperty(process, "arch", arch);
      }
      expect(ran).toEqual([]);
    });

    it("answers 503, never a refusal of the clip, when the sandbox or ffmpeg cannot start", async () => {
      const missing: RunFfmpeg = async () => {
        throw Object.assign(new Error("spawn /usr/bin/bwrap ENOENT"), {
          code: "ENOENT",
        });
      };
      await expect(
        refusal(normaliseVideo(CLIP, undefined, missing)),
      ).resolves.toEqual({ status: 503, code: "service_unavailable" });
      const denied: RunFfmpeg = async () =>
        ok({
          exitCode: 1,
          stderr: "bwrap: No permissions to create new namespace",
        });
      await expect(
        refusal(normaliseVideo(CLIP, undefined, denied)),
      ).resolves.toEqual({ status: 503, code: "service_unavailable" });
    });
  });

  describe("runFfmpeg", () => {
    it("hands the child its seccomp filter as file descriptor 3, and nothing when there is none", async () => {
      const dir = await mkdtemp(join(tmpdir(), "apparule-fd-"));
      try {
        const filter = Buffer.from("0123456789abcdef");
        const read = [
          "-e",
          "const fs=require('fs');let t='no fd';try{t=fs.readFileSync(3,'latin1')}catch(e){t='no fd '+e.code}process.stderr.write(t)",
        ];
        const given = await runFfmpeg(process.execPath, read, {
          stopAtUs: 1e12,
          timeoutMs: 20_000,
          cwd: dir,
          seccomp: filter,
        });
        expect(given.stderr).toBe("0123456789abcdef");
        const none = await runFfmpeg(process.execPath, read, {
          stopAtUs: 1e12,
          timeoutMs: 20_000,
          cwd: dir,
        });
        expect(none.stderr).toMatch(/^no fd/);
      } finally {
        await rm(dir, { recursive: true, force: true });
      }
    });

    it("starts the child in its directory with none of the service's environment", async () => {
      process.env.APPARULE_TEST_SECRET = "hunter2";
      try {
        const dir = await mkdtemp(join(tmpdir(), "apparule-env-"));
        const result = await runFfmpeg(
          process.execPath,
          [
            "-e",
            "process.stderr.write(JSON.stringify({env: process.env, cwd: process.cwd()}))",
          ],
          { stopAtUs: 1e12, timeoutMs: 20_000, cwd: dir },
        );
        const seen = JSON.parse(result.stderr) as {
          env: Record<string, string>;
          cwd: string;
        };
        // (macOS adds one variable of its own to every process.)
        expect(
          Object.keys(seen.env).filter((k) => !k.startsWith("__")),
        ).toEqual(expect.arrayContaining(["LC_ALL", "PATH"]));
        expect(
          Object.keys(seen.env)
            .filter((k) => !k.startsWith("__"))
            .sort(),
        ).toEqual(["LC_ALL", "PATH"]);
        expect(result.stderr).not.toContain("hunter2");
        expect(await realpath(seen.cwd)).toBe(await realpath(dir));
        await rm(dir, { recursive: true, force: true });
      } finally {
        delete process.env.APPARULE_TEST_SECRET;
      }
    });
  });
});
