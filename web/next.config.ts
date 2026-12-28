import { readdirSync, readFileSync } from "node:fs";
import type { NextConfig } from "next";
import { PHASE_DEVELOPMENT_SERVER } from "next/constants";

const { name, version } = JSON.parse(
  readFileSync("./package.json", "utf8"),
) as {
  name: string;
  version: string;
};

const testMode = process.env.NEXT_PUBLIC_TEST_MODE === "true";

// What the page may load. Paystack's inline checkout, Cloudflare Turnstile, Datadog browser intake and the
// run.app uploads and sockets hosts are the only third parties; everything else is the page's own origin.
// Inline scripts stay allowed because the root layout inlines the theme, language and structured-data scripts
// and Next inlines its own hydration data; a nonce would need a middleware that makes every page dynamic.
const origin = (url: string | undefined): string[] => {
  try {
    return url ? [new URL(url).origin] : [];
  } catch {
    return [];
  }
};

const contentSecurityPolicy = (development: boolean): string => {
  const ddSite = process.env.NEXT_PUBLIC_DD_SITE?.trim() || "datadoghq.com";
  // The browser SDKs post to browser-intake-<site with its dots but the last dashed>.
  const ddIntake = `browser-intake-${ddSite.replace(/\.(?=.*\.)/g, "-")}`;
  const extra = [
    `https://${ddIntake}`,
    `https://*.${ddSite}`,
    ...origin(process.env.NEXT_PUBLIC_API_URL),
    ...origin(process.env.NEXT_PUBLIC_MEDIA_URL),
    ...(development
      ? ["http://localhost:*", "ws://localhost:*", "ws://127.0.0.1:*"]
      : []),
  ];
  const more = (sources: string[]) => sources.join(" ");
  const list = (name: string, sources: string[]) =>
    `${name} ${sources.join(" ")}`;
  // Whole directives are literals so the observability check reads them.
  return [
    "default-src 'self'",
    "base-uri 'self'",
    "object-src 'none'",
    "form-action 'self'",
    "frame-ancestors 'none'",
    list("script-src", [
      "'self'",
      "'unsafe-inline'",
      "https://js.paystack.co",
      "https://challenges.cloudflare.com",
      // Cloudflare injects its Web Analytics beacon at the zone.
      "https://static.cloudflareinsights.com",
      // React's dev tooling evaluates code; a production build never does.
      ...(development ? ["'unsafe-eval'"] : []),
    ]),
    "style-src 'self' 'unsafe-inline'",
    list("img-src", [
      "'self'",
      "data:",
      "blob:",
      "https:",
      ...(development ? ["http:"] : []),
    ]),
    list("media-src", [
      "'self'",
      "blob:",
      "https:",
      ...(development ? ["http:"] : []),
    ]),
    "font-src 'self' data:",
    // The landing scenes and the body viewer fetch a file, then hand the loaders its blob. The open-source
    // edition reads its star count from GitHub; the show media hosts sit beside the build's own NEXT_PUBLIC_MEDIA_URL. hls.js fetches playlists from the API and signed segments from the CDN or the bucket.
    `connect-src 'self' blob: https://*.run.app wss://*.run.app https://api.paystack.co https://checkout.paystack.com https://api.github.com https://media.apparule.com https://staging-media.apparule.com https://*.apparule.com https://storage.googleapis.com https://*.browser-intake-datadoghq.com https://cloudflareinsights.com ${more(extra)}`,
    "frame-src https://checkout.paystack.com https://standard.paystack.co https://challenges.cloudflare.com",
    // Datadog session replay compresses in a blob worker.
    "worker-src 'self' blob:",
    "manifest-src 'self'",
  ].join("; ");
};

// Payment stays with the page and Paystack's checkout frame; the camera and microphone belong to the page alone (stories, Reels and going live ask the browser), and location is never used on the web.
const permissionsPolicy = [
  "camera=(self)",
  "microphone=(self)",
  "geolocation=()",
  'payment=(self "https://checkout.paystack.com")',
  "usb=()",
  "bluetooth=()",
  "serial=()",
].join(", ");

const securityHeaders = (development: boolean) => [
  { key: "Content-Security-Policy", value: contentSecurityPolicy(development) },
  {
    key: "Strict-Transport-Security",
    value: "max-age=31536000; includeSubDomains",
  },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: permissionsPolicy },
];

const baseConfig: NextConfig = {
  // The production build type-checks app code only; tests import next.config, which App Hosting's adapter replaces.
  typescript: { tsconfigPath: "tsconfig.build.json" },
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
  // The home page is the first page most visitors load, and a Lighthouse mobile run on it is bounded by its requests (six
  // connections, 150 ms each): merge its client scripts into ten or so bigger chunks instead of fifteen to twenty-three,
  // at the cost of some code other pages do not use (issue 458).
  experimental: {
    // Next would load the server code of every route at start, on the one CPU the first visitor is waiting for (ENG-309).
    preloadEntriesOnStart: false,
    turbopackChunking: {
      priorityRoutes: [/^\/$/],
      priorityBoost: 10,
      requestCost: 600_000,
      minChunkSize: 250_000,
      maxMergeChunkSize: 400_000,
    },
  },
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

// A public file's URL carries its content hash as ?v= (src/lib/public-asset.ts), so that URL never
// changes content: browsers and the CDN keep it a year instead of revalidating every 4 hours. One rule
// per file in the manifest, matching its exact path and current hash, so no route, API call or other
// query can pick up a public, year-long Cache-Control.
const IMMUTABLE = [
  { key: "Cache-Control", value: "public, max-age=31536000, immutable" },
];
export function hashedPublicAssetRules(hashes: Record<string, string>) {
  return Object.entries(hashes).map(([path, hash]) => ({
    source: path,
    has: [{ type: "query" as const, key: "v", value: hash }],
    headers: IMMUTABLE,
  }));
}
const HASHED_PUBLIC_ASSETS = hashedPublicAssetRules(
  JSON.parse(readFileSync("./src/lib/public-asset-hashes.json", "utf8")),
);

// Crawl headers, from the config and not from a proxy: a proxy (middleware) made App Hosting stop serving web/public
// (every /brand, /landing and /og-image.png answered 404 on staging), while config headers are what it already honours.
//
// A host that is not this deployment's own public one (staging, previews) is noindex, and is not stored by a shared cache
// so a spoofed X-Forwarded-Host cannot leave noindex in front of the real host. The host is read as src/lib/crawl-host.ts
// does: the first X-Forwarded-Host, with no header meaning the live host (fail open). The open-source edition's own
// profiles, looks, Reels, events and their cards are never indexed (staging test data lives on that host).
const ownHost = (): string => {
  const site = process.env.NEXT_PUBLIC_SITE_URL?.trim();
  if (site) return new URL(site).host;
  return process.env.NEXT_PUBLIC_EDITION === "open-source"
    ? "apparule.cuesoft.io"
    : "apparule.com";
};
const NOINDEX = { key: "X-Robots-Tag", value: "noindex, nofollow" };

const escapeRe = (text: string): string =>
  text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

/** Every file under a directory, as paths relative to it ("/brand/mark.svg"). */
const filesUnder = (dir: string, base = ""): string[] =>
  readdirSync(`${dir}${base}`, { withFileTypes: true }).flatMap((entry) =>
    entry.isDirectory()
      ? filesUnder(dir, `${base}/${entry.name}`)
      : [`${base}/${entry.name}`],
  );

/**
 * The paths of web/public as regex alternatives, from the files themselves and not from what a path looks like (a
 * dotted username is a page). A top-level folder no route shares its name with is one prefix; a folder a route does
 * share (public/reels beside /reels/{id}) is listed file by file, so the route keeps its headers.
 */
export function publicPathPatterns(
  publicDir = "./public",
  appDir = "./src/app",
): string[] {
  const routes = new Set(
    readdirSync(appDir, { withFileTypes: true })
      .filter((entry) => entry.isDirectory())
      .map((entry) => entry.name.replace(/^\[.*\]$/, "")),
  );
  const patterns = new Set<string>();
  for (const file of filesUnder(publicDir)) {
    const top = file.split("/")[1];
    const isFolder = file.split("/").length > 2;
    patterns.add(
      isFolder && !routes.has(top)
        ? `${escapeRe(top)}/`
        : escapeRe(file.slice(1)),
    );
  }
  // The icon files beside the pages in src/app (favicon.ico, icon.svg, apple-icon.png) are served as files too.
  for (const entry of readdirSync(appDir, { withFileTypes: true }))
    if (
      entry.isFile() &&
      /^(favicon|icon|apple-icon)\.[a-z0-9]+$/.test(entry.name)
    )
      patterns.add(escapeRe(entry.name));
  return [...patterns].sort();
}

/** The alternatives of publicPathPatterns as one regex fragment: a folder prefix matches on its own, a file only whole. */
function publicPathAlternatives(): string {
  const patterns = publicPathPatterns();
  const folders = patterns.filter((p) => p.endsWith("/"));
  const files = patterns.filter((p) => !p.endsWith("/"));
  return [
    ...folders,
    ...(files.length ? [`(?:${files.join("|")})$`] : []),
  ].join("|");
}

export function crawlHeaderRules() {
  const own = escapeRe(ownHost());
  return [
    {
      // Pages only: not the framework's files, the link cards (/og) or a file of web/public, whose hashed copies carry
      // their own immutable cache rule.
      source: `/((?!_next/|og/|${publicPathAlternatives()}).*)`,
      has: [
        {
          type: "header" as const,
          key: "x-forwarded-host",
          value: `(?!${own}(?:,|:\\d+|$)).+`,
        },
      ],
      headers: [
        NOINDEX,
        { key: "Cache-Control", value: "private, no-store" },
        // The answer depends on the host header, so no cache may serve it for another.
        { key: "Vary", value: "X-Forwarded-Host" },
      ],
    },
    ...(process.env.NEXT_PUBLIC_EDITION === "open-source"
      ? [
          {
            source: "/:kind(u|p|reels|e|og)/:path*",
            headers: [NOINDEX],
          },
        ]
      : []),
  ];
}

// `*.dev.tsx` / `*.dev.ts` under src/app are routes only in `next dev`.
export default function config(phase: string): NextConfig {
  const pageExtensions = ["tsx", "ts", "jsx", "js"];
  const development = phase === PHASE_DEVELOPMENT_SERVER;
  const headers: NextConfig["headers"] = async () => [
    { source: "/:path*", headers: securityHeaders(development) },
    ...crawlHeaderRules(),
    ...(development ? [] : HASHED_PUBLIC_ASSETS),
  ];
  return development
    ? {
        ...baseConfig,
        headers,
        pageExtensions: [...pageExtensions, "dev.tsx", "dev.ts"],
      }
    : { ...baseConfig, headers, pageExtensions };
}
