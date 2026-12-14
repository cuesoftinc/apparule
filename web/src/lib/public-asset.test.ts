// A /landing/ file's URL must change with its bytes: the server's ETag is its size and a fixed modified
// time, so a same-size change (garment-motion.bin, Dec 2026) would otherwise stay cached on the CDN.
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { landingAsset, publicAsset } from "./public-asset";
import demoImageLoader from "./demo-image-loader";
import { SCENE_ASSETS } from "@/components/landing/scenes/sceneManager";

const PUBLIC = join(__dirname, "../../public");

describe("publicAsset", () => {
  it("versions a file by its own content hash", () => {
    const path = "/landing/models/garment-motion.bin";
    const hash = createHash("sha256")
      .update(readFileSync(join(PUBLIC, path)))
      .digest("hex")
      .slice(0, 10);
    expect(landingAsset(path)).toBe(`${path}?v=${hash}`);
  });

  it("gives the 3D drape and every scene asset a versioned URL", () => {
    expect(SCENE_ASSETS.garmentMotion).toMatch(
      /^\/landing\/models\/garment-motion\.bin\?v=[0-9a-f]{10}$/,
    );
    for (const url of Object.values(SCENE_ASSETS))
      expect(url).toMatch(/\?v=[0-9a-f]{10}$/);
  });

  it("throws outside production for a path with no file", () => {
    expect(() => landingAsset("/landing/models/missing.bin")).toThrow(
      "no file at public/landing/models/missing.bin",
    );
  });

  it("versions every public folder, not only the landing", () => {
    for (const path of [
      "/og-image.png",
      "/demo/outfit-w00.w384.webp",
      "/reels/avatar-kemi.asoebi.jpg",
      "/dev-assets/chosen-garment.glb",
    ])
      expect(publicAsset(path)).toMatch(/\?v=[0-9a-f]{10}$/);
  });

  it("hands next/image the demo variant's own versioned URL", () => {
    expect(
      demoImageLoader({ src: publicAsset("/demo/outfit-w00.jpg"), width: 300 }),
    ).toBe(publicAsset("/demo/outfit-w00.w384.webp"));
  });
});
