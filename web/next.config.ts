import { readFileSync } from "node:fs";
import type { NextConfig } from "next";
import { PHASE_DEVELOPMENT_SERVER } from "next/constants";

const { name, version } = JSON.parse(
  readFileSync("./package.json", "utf8"),
) as {
  name: string;
  version: string;
};

const testMode = process.env.NEXT_PUBLIC_TEST_MODE === "true";

const baseConfig: NextConfig = {
  // Browser sourcemaps are uploaded to Datadog in the build and then removed.
  productionBrowserSourceMaps: true,
  env: {
    NEXT_PUBLIC_DD_SERVICE: name,
    NEXT_PUBLIC_DD_VERSION: version,
    // TEST_MODE never reports to Datadog: an `env` entry outranks the build's
    // own NEXT_PUBLIC_ value, and without these two ids the standard's
    // instrumentation-client starts no RUM and no logs.
    ...(testMode
      ? { NEXT_PUBLIC_DD_APPLICATION_ID: "", NEXT_PUBLIC_DD_CLIENT_TOKEN: "" }
      : {}),
  },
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
  // The dev indicator sits bottom-right, clear of the rail; in TEST_MODE (the
  // browser suite's dev server) it is off, because it covers bottom-right
  // controls such as a thread's Send button, which a production build never has.
  devIndicators: testMode ? false : { position: "bottom-right" },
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
