import type { NextConfig } from "next";
import { PHASE_DEVELOPMENT_SERVER } from "next/constants";

const baseConfig: NextConfig = {
  // Emit a minimal, self-contained production server (.next/standalone/server.js)
  // for a small production Docker image.
  output: "standalone",
  // Demo imagery pipeline: the Firebase App Hosting adapter disables the
  // runtime image optimizer at deploy build time (it injects
  // `images.unoptimized = true` whenever no loader is configured), so
  // `/_next/image` does not exist on the live deploy. Instead, next/image
  // routes through the custom loader below onto pre-generated WebP variants
  // committed next to the originals (scripts/generate-demo-image-variants.mjs).
  // deviceSizes/imageSizes match the variant width buckets 1:1 so srcset
  // candidates and files on disk line up exactly.
  images: {
    loader: "custom",
    loaderFile: "./src/lib/demo-image-loader.ts",
    deviceSizes: [384, 640, 960],
    imageSizes: [128],
  },
  // The dev indicator's default bottom-left position can sit
  // over app chrome during local `next dev` runs — bottom-right stays clear
  // of content.
  devIndicators: { position: "bottom-right" },
};

// `*.dev.tsx` / `*.dev.ts` under src/app are routes only in `next dev`.
export default function config(phase: string): NextConfig {
  const pageExtensions = ["tsx", "ts", "jsx", "js"];
  return phase === PHASE_DEVELOPMENT_SERVER
    ? {
        ...baseConfig,
        pageExtensions: [...pageExtensions, "dev.tsx", "dev.ts"],
      }
    : { ...baseConfig, pageExtensions };
}
