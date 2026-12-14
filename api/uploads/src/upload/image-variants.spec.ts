import sharp from "sharp";
import {
  cacheControlFor,
  encodeVariants,
  hasLadder,
  storePicture,
  variantKey,
} from "./image-variants";

const jpeg = (width: number, height: number): Promise<Buffer> =>
  sharp({ create: { width, height, channels: 3, background: "#7a5" } })
    .jpeg({ quality: 90 })
    .toBuffer();

describe("image variants", () => {
  it("names each copy beside its master", () => {
    expect(variantKey("apparule/stg/tmp/post_media/p/t/0.jpg", 640)).toBe(
      "apparule/stg/tmp/post_media/p/t/0.w640.webp",
    );
  });

  it("never gives a capture a ladder or a cache header", () => {
    expect(hasLadder("capture")).toBe(false);
    expect(cacheControlFor("capture")).toBeUndefined();
    expect(cacheControlFor("post_media")).toContain("immutable");
    expect(cacheControlFor("attachment")).toMatch(/^private/);
  });

  it("encodes only the widths below the master's own, as WebP", async () => {
    const out = await encodeVariants(await jpeg(800, 1000), 800);
    expect(out.map((v) => [v.width, v.height])).toEqual([
      [320, 400],
      [640, 800],
    ]);
    for (const v of out)
      expect((await sharp(v.data).metadata()).format).toBe("webp");
  });

  it("stores a capture byte for byte, ladder-free", async () => {
    const calls: string[] = [];
    const data = await jpeg(1350, 1688);
    const store = {
      store: async (key: string, d: Buffer, type: string) => {
        calls.push(key);
        expect(type).toBe("image/jpeg");
        expect(d.equals(data)).toBe(true);
        return {
          bucket: "b",
          key,
          size: d.length,
          content_type: type,
          sha256: "",
        };
      },
    };
    await storePicture(store, "capture", "p/tmp/capture/s/t/front.jpg", {
      data,
      width: 1350,
    });
    expect(calls).toEqual(["p/tmp/capture/s/t/front.jpg"]);
  });

  it("records on the master only the copies it wrote", async () => {
    const calls: Array<[string, Record<string, string> | undefined]> = [];
    const store = {
      store: async (
        key: string,
        d: Buffer,
        type: string,
        _sha: string,
        _cache?: string,
        meta?: Record<string, string>,
      ) => {
        calls.push([key, meta]);
        return {
          bucket: "b",
          key,
          size: d.length,
          content_type: type,
          sha256: "",
        };
      },
    };
    await storePicture(store, "post_media", "p/tmp/post_media/x/t/0.jpg", {
      data: await jpeg(800, 1000),
      width: 800,
    });
    expect(calls).toEqual([
      ["p/tmp/post_media/x/t/0.w320.webp", undefined],
      ["p/tmp/post_media/x/t/0.w640.webp", undefined],
      ["p/tmp/post_media/x/t/0.jpg", { variants: "320,640" }],
    ]);
    calls.length = 0;
    await storePicture(store, "post_media", "p/tmp/post_media/x/t/1.jpg", {
      data: await jpeg(300, 300),
      width: 300,
    });
    expect(calls).toEqual([["p/tmp/post_media/x/t/1.jpg", undefined]]);
  });
});
