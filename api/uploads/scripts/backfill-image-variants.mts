// Backfill the WebP ladder beside every picture stored before it existed
// (docs/flows/image-delivery.md). It lists the pictures api/common serves
// (media/ and attachments/ of one environment's prefix, and tmp/ and review/
// for uploads still waiting), skips what has no ladder by design (capture
// photos, video posters, try-on renders, 3D previews), and writes each missing
// rung with the same encoder the gateway uses. Once a master's copies all
// exist it records their widths on the master (metadata `variants`), which is
// what makes api/common offer them; until then clients get the master alone.
// It also sets the immutable Cache-Control on a master that has none. Master
// bytes are never rewritten.
//
// Dry run by default: it prints what it would write. Run from api/uploads with
// Application Default Credentials (or GOOGLE_OAUTH_ACCESS_TOKEN) that may write the bucket:
//
//   node scripts/backfill-image-variants.mts --bucket <bucket> --prefix apparule/stg
//   node scripts/backfill-image-variants.mts --bucket <bucket> --prefix apparule/stg --apply
//
// Production needs --confirm-production as well; run it before the release
// that ships the ladder, so every picture has its rungs when the API offers them.
import { Storage, type File } from "@google-cloud/storage";
import { GoogleAuth, OAuth2Client } from "google-auth-library";
import {
  IMMUTABLE_PRIVATE,
  IMMUTABLE_PUBLIC,
  VARIANTS_METADATA,
  VARIANT_WIDTHS,
  encodeVariants,
  variantKey,
  variantsMetadata,
} from "../src/upload/image-variants.ts";

const args = process.argv.slice(2);
const flag = (name: string) => args.includes(`--${name}`);
const value = (name: string) => {
  const at = args.indexOf(`--${name}`);
  return at >= 0 ? args[at + 1] : undefined;
};

const bucketName = value("bucket");
const prefix = value("prefix")?.replace(/\/+$/, "");
const apply = flag("apply");
const limit = Number(value("limit") ?? Infinity);
if (!bucketName || !prefix) {
  console.error(
    "usage: backfill-image-variants.mts --bucket <bucket> --prefix apparule/<env> [--apply] [--limit n] [--confirm-production]",
  );
  process.exit(2);
}
if (/\/prd$/.test(prefix) && apply && !flag("confirm-production")) {
  console.error(
    "refusing to write production without --confirm-production (run a dry run first)",
  );
  process.exit(2);
}

/** Where pictures live, and the header each area's objects carry. */
const AREAS: Array<[area: string, cacheControl: string]> = [
  ["media/", IMMUTABLE_PUBLIC],
  ["attachments/", IMMUTABLE_PRIVATE],
  ["tmp/", IMMUTABLE_PUBLIC],
  ["review/", IMMUTABLE_PUBLIC],
];
/** Pictures written by other services, or measurement photos: never a ladder. */
const SKIP = [
  "tmp/capture/",
  "review/capture/",
  "media/video/",
  "media/tryon-render/",
  "media/garment3d/",
];
/** tmp/ and review/ keep the header of their kind: an attachment stays private. */
const headerFor = (rest: string, areaHeader: string) =>
  /^(tmp|review)\/attachment\//.test(rest) ? IMMUTABLE_PRIVATE : areaHeader;

// Application Default Credentials, or an access token in GOOGLE_OAUTH_ACCESS_TOKEN
// (`gcloud auth print-access-token`), the variable the IaC runs use.
const token = process.env.GOOGLE_OAUTH_ACCESS_TOKEN;
const oauth = new OAuth2Client();
oauth.setCredentials({ access_token: token });
const bucket = new Storage({
  ...(token ? { authClient: new GoogleAuth({ authClient: oauth }) } : {}),
  projectId: process.env.GOOGLE_CLOUD_PROJECT ?? "apparule-backfill",
}).bucket(bucketName);
const totals = {
  masters: 0,
  complete: 0,
  rungs: 0,
  bytes: 0,
  headers: 0,
  recorded: 0,
  failed: 0,
};

const masterBytes = async (file: File): Promise<Buffer> => {
  const [data] = await file.download();
  return data;
};

for (const [area, areaHeader] of AREAS) {
  const [files] = await bucket.getFiles({ prefix: `${prefix}/${area}` });
  const names = new Set(files.map((f) => f.name));
  for (const file of files) {
    if (totals.masters >= limit) break;
    const rest = file.name.slice(prefix.length + 1);
    if (!rest.endsWith(".jpg") || SKIP.some((s) => rest.startsWith(s)))
      continue;
    totals.masters++;
    const header = headerFor(rest, areaHeader);
    try {
      const [meta] = await file.getMetadata();
      const recorded = String(meta.metadata?.[VARIANTS_METADATA] ?? "");
      const recordedWidths = recorded ? recorded.split(",").map(Number) : [];
      // A master is done when it records its copies, every recorded copy
      // exists, and it carries its header: nothing to download.
      if (
        recorded &&
        recordedWidths.every((w) => names.has(variantKey(file.name, w))) &&
        meta.cacheControl
      ) {
        totals.complete++;
        continue;
      }
      const data = await masterBytes(file);
      const { default: sharp } = await import("sharp");
      const width = (await sharp(data).metadata()).width ?? 0;
      const wanted = VARIANT_WIDTHS.filter((w) => w < width);
      for (const rung of await encodeVariants(data, width)) {
        const key = variantKey(file.name, rung.width);
        if (names.has(key)) continue;
        totals.rungs++;
        totals.bytes += rung.data.length;
        console.log(
          `${apply ? "write" : "would write"} ${key} (${rung.data.length} B)`,
        );
        if (apply)
          await bucket.file(key).save(rung.data, {
            resumable: false,
            contentType: "image/webp",
            metadata: { cacheControl: header },
          });
      }
      // Recorded only after every copy is written: api/common offers exactly
      // the recorded widths, so a master never names a copy that is not there.
      const record = variantsMetadata(wanted)[VARIANTS_METADATA];
      const patch: {
        cacheControl?: string;
        metadata?: Record<string, string>;
      } = {};
      if (!meta.cacheControl) {
        totals.headers++;
        patch.cacheControl = header;
      }
      if (wanted.length > 0 && record !== recorded) {
        totals.recorded++;
        patch.metadata = { [VARIANTS_METADATA]: record };
      }
      if (Object.keys(patch).length > 0) {
        console.log(
          `${apply ? "set" : "would set"} ${JSON.stringify(patch)} on ${file.name}`,
        );
        if (apply) await file.setMetadata(patch);
      }
    } catch (error) {
      totals.failed++;
      console.error(`failed ${file.name}: ${(error as Error).message}`);
    }
  }
}

console.log(
  `${apply ? "done" : "dry run"}: ${totals.masters} pictures, ${totals.complete} already complete, ` +
    `${totals.rungs} rungs (${Math.round(totals.bytes / 1024)} KiB), ${totals.headers} headers, ` +
    `${totals.recorded} ladders recorded, ${totals.failed} failed`,
);
process.exit(totals.failed > 0 ? 1 : 0);
