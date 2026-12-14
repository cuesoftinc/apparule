import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { MAX_EDGE, shrinkPhoto } from "./shrink-photo";

const photo = (type = "image/jpeg", name = "IMG_0001.HEIC.jpeg") =>
  new File([new Uint8Array(64)], name, { type, lastModified: 7 });

describe("shrinkPhoto", () => {
  let drawn: { width: number; height: number } | null;
  let quality: number | undefined;
  let size = { width: 4032, height: 3024 };

  beforeEach(() => {
    drawn = null;
    quality = undefined;
    size = { width: 4032, height: 3024 };
    vi.stubGlobal(
      "createImageBitmap",
      vi.fn(async (_file: File, options?: ImageBitmapOptions) => {
        expect(options?.imageOrientation).toBe("from-image");
        return { ...size, close: vi.fn() };
      }),
    );
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(
      function (this: HTMLCanvasElement) {
        return {
          fillRect: vi.fn(),
          drawImage: vi.fn(() => {
            drawn = { width: this.width, height: this.height };
          }),
        } as unknown as CanvasRenderingContext2D;
      } as never,
    );
    vi.spyOn(HTMLCanvasElement.prototype, "toBlob").mockImplementation(
      (done: BlobCallback, _type?: string, q?: number) => {
        quality = q;
        done(new Blob([new Uint8Array(8)], { type: "image/jpeg" }));
      },
    );
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("scales a camera photo to 2048 px on its long edge as a JPEG at 0.95", async () => {
    const out = await shrinkPhoto(photo());
    expect(drawn).toEqual({ width: MAX_EDGE, height: 1536 });
    expect(quality).toBe(0.95);
    expect(out.type).toBe("image/jpeg");
    expect(out.name).toBe("IMG_0001.HEIC.jpg");
  });

  it("sends a photo already within the bound untouched", async () => {
    size = { width: 1350, height: 1688 };
    const file = photo();
    expect(await shrinkPhoto(file)).toBe(file);
    expect(drawn).toBeNull();
  });

  it("refuses a HEIC or HEIF photo by type or by name", async () => {
    for (const file of [
      photo("image/heic", "a.jpg"),
      photo("image/heif", "a.jpg"),
      photo("", "a.HEIC"),
      photo("application/octet-stream", "b.heif"),
    ])
      await expect(shrinkPhoto(file)).rejects.toMatchObject({
        code: "unsupported_type",
        status: 415,
        message: "Upload a JPEG, PNG or WebP photo",
      });
  });

  it("leaves clips to the gateway", async () => {
    const clip = photo("video/mp4", "a.mp4");
    expect(await shrinkPhoto(clip)).toBe(clip);
  });
});
