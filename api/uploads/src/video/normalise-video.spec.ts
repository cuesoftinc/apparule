import { writeFile } from "node:fs/promises";
import { ApiError } from "../errors/api-error";
import {
  DEFAULT_VIDEO_LIMITS,
  type FfmpegResult,
  normaliseVideo,
  type RunFfmpeg,
} from "./normalise-video";

const ok = (over: Partial<FfmpegResult> = {}): FfmpegResult => ({
  exitCode: 0,
  stderr: "",
  outTimeUs: 6_000_000,
  frames: 180,
  stopped: null,
  ...over,
});

/** Plays ffmpeg: the encode writes the output file, the decode only reports. */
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
  it("re-encodes to one bounded video stream and counts the length on the output", async () => {
    const calls: string[][] = [];
    const out = await normaliseVideo(
      Buffer.from("clip"),
      DEFAULT_VIDEO_LIMITS,
      fake(ok(), ok({ outTimeUs: 5_900_000, frames: 177 }), calls),
    );
    expect(out).toEqual({
      data: Buffer.from("normalised"),
      seconds: 5.9,
      frames: 177,
    });
    const [encode, decode] = calls;
    // Video only, constant rate, metadata and extra streams dropped.
    expect(encode).toEqual(
      expect.arrayContaining(["-an", "-sn", "-dn", "-map", "0:v:0"]),
    );
    expect(encode.join(" ")).toContain("-map_metadata -1");
    expect(encode.join(" ")).toContain("-map_chapters -1");
    expect(encode.join(" ")).toContain("fps=30");
    expect(encode.join(" ")).toContain("min(1280,iw)");
    // The second pass decodes what will be handed over, to a null sink.
    expect(decode.slice(-3)).toEqual(["-f", "null", "-"]);
    expect(decode.join(" ")).toContain("out.mp4");
  });

  it("refuses a clip past the limit while it is still being encoded", async () => {
    const calls: string[][] = [];
    await expect(
      refusal(
        normaliseVideo(
          Buffer.from("clip"),
          DEFAULT_VIDEO_LIMITS,
          fake(ok({ stopped: "limit", outTimeUs: 120_000_001 }), ok(), calls),
        ),
      ),
    ).resolves.toEqual({ status: 422, code: "video_too_long" });
    expect(calls).toHaveLength(1);
  });

  it("refuses an output that decodes longer than the limit, whatever the header said", async () => {
    await expect(
      refusal(
        normaliseVideo(
          Buffer.from("clip"),
          { ...DEFAULT_VIDEO_LIMITS, maxSeconds: 5 },
          fake(ok(), ok({ outTimeUs: 6_000_000 })),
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
      refusal(
        normaliseVideo(Buffer.from("clip"), undefined, fake(encode, ok())),
      ),
    ).resolves.toEqual({ status: 422, code: "undecodable_video" });
  });

  it.each([
    ["an error while decoding the output", ok({ stderr: "corrupt frame" })],
    ["a truncated decode", ok({ exitCode: null })],
    ["no frames", ok({ frames: 0 })],
  ])("fails closed on %s when it checks the output", async (_name, decode) => {
    await expect(
      refusal(
        normaliseVideo(Buffer.from("clip"), undefined, fake(ok(), decode)),
      ),
    ).resolves.toEqual({ status: 422, code: "undecodable_video" });
  });

  it("refuses when ffmpeg cannot run at all", async () => {
    const missing: RunFfmpeg = async () => {
      throw new Error("spawn ffmpeg ENOENT");
    };
    await expect(
      refusal(normaliseVideo(Buffer.from("clip"), undefined, missing)),
    ).resolves.toEqual({ status: 422, code: "undecodable_video" });
  });

  it("leaves nothing behind in the temp directory", async () => {
    let dir = "";
    const run: RunFfmpeg = async (_b, args) => {
      dir = args[args.indexOf("-i") + 1].replace(/\/in\.bin$/, "");
      throw new Error("boom");
    };
    await refusal(normaliseVideo(Buffer.from("clip"), undefined, run));
    const { existsSync } = await import("node:fs");
    expect(dir).toContain("apparule-video-");
    expect(existsSync(dir)).toBe(false);
  });
});
