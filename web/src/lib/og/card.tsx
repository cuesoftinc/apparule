// The 1200x630 link card of a public profile, look, Reel or event: the landing's violet ground, the Apparule wordmark,
// the title and a line under it, and the person's or the look's picture on the right. Drawn with next/og, so it needs
// no browser; one function for every kind keeps the cards one family.
import { readFile } from "node:fs/promises";
import path from "node:path";
import { ImageResponse } from "next/og";
import { freshImport } from "@/lib/fresh-import";

export const CARD_SIZE = { width: 1200, height: 630 } as const;

const GROUND = "#6d5be8"; // --apparule-brand, the landing's violet
const INK = "#ffffff";
const SOFT = "#e4e0fb";
const IMAGE_TIMEOUT_MS = 3000;
const IMAGE_MAX_BYTES = 6_000_000;
const IMAGE_TYPES = /^image\/(png|jpe?g|gif|webp)/i;

export interface CardContent {
  /** What the card is: shown small above the title, e.g. "Designer" or "Reel". */
  label: string;
  title: string;
  line?: string;
  /** A picture to show on the right, fetched here; a card without one shows the mark. */
  imageUrl?: string | null;
  /** A round picture (a person) rather than a full-height one (a look). */
  round?: boolean;
}

/** A remote picture as a data URL, or null when it is slow, large, or not a format the card draws. */
export async function pictureData(
  url: string | null | undefined,
): Promise<string | null> {
  if (!url) return null;
  try {
    const res = await fetch(url, {
      signal: AbortSignal.timeout(IMAGE_TIMEOUT_MS),
      cache: "no-store",
    });
    const type = res.headers.get("content-type") ?? "";
    if (!res.ok || !IMAGE_TYPES.test(type)) return null;
    const bytes = Buffer.from(await res.arrayBuffer());
    if (bytes.length === 0 || bytes.length > IMAGE_MAX_BYTES) return null;
    return `data:${type.split(";")[0]};base64,${bytes.toString("base64")}`;
  } catch {
    return null;
  }
}

/** The wordmark from public/brand as a data URL; null when the file is not beside the server (the card then spells the name). */
async function wordmark(): Promise<string | null> {
  try {
    const svg = await readFile(
      path.join(process.cwd(), "public", "brand", "wordmark-dark.svg"),
    );
    return `data:image/svg+xml;base64,${svg.toString("base64")}`;
  } catch {
    return null;
  }
}

const clip = (text: string, max: number): string => {
  const flat = text.replace(/\s+/g, " ").trim();
  return flat.length <= max ? flat : `${flat.slice(0, max - 1).trimEnd()}…`;
};

const titleSize = (title: string): number =>
  title.length <= 24 ? 76 : title.length <= 44 ? 62 : 50;

// Short and never stale-served: a look or account that went private or was removed stops showing within a minute.
const CACHE = "public, max-age=60, s-maxage=60";

/**
 * A photograph makes a PNG card about a megabyte, which some apps (WhatsApp wants under 300 KB) will not preview, so the
 * card is re-encoded as JPEG when sharp is there; without it the PNG is served as drawn.
 */
async function slimmed(card: ImageResponse): Promise<Response> {
  try {
    const { default: sharp } = await freshImport(() => import("sharp"));
    const jpeg = await sharp(Buffer.from(await card.clone().arrayBuffer()))
      .jpeg({ quality: 84, mozjpeg: true })
      .toBuffer();
    return new Response(new Uint8Array(jpeg), {
      headers: { "Content-Type": "image/jpeg", "Cache-Control": CACHE },
    });
  } catch {
    return card;
  }
}

/** The card as an image response, cached for an hour at the edge and a day stale. */
export async function renderCard(content: CardContent): Promise<Response> {
  const [picture, mark] = await Promise.all([
    pictureData(content.imageUrl),
    wordmark(),
  ]);
  const title = clip(content.title, 70);
  const line = content.line ? clip(content.line, 120) : "";
  const card = new ImageResponse(
    <div
      style={{
        width: "100%",
        height: "100%",
        display: "flex",
        background: GROUND,
        color: INK,
        fontFamily: "sans-serif",
      }}
    >
      <div
        style={{
          display: "flex",
          flexDirection: "column",
          justifyContent: "space-between",
          width: picture ? 640 : 1200,
          padding: "56px 64px",
        }}
      >
        {mark ? (
          // eslint-disable-next-line @next/next/no-img-element -- next/og draws plain img elements
          <img src={mark} width={228} height={48} alt="" />
        ) : (
          <div style={{ display: "flex", fontSize: 40, fontWeight: 700 }}>
            Apparule
          </div>
        )}
        <div style={{ display: "flex", flexDirection: "column" }}>
          <div
            style={{
              display: "flex",
              fontSize: 26,
              letterSpacing: 3,
              color: SOFT,
              textTransform: "uppercase",
            }}
          >
            {content.label}
          </div>
          <div
            style={{
              display: "flex",
              fontSize: titleSize(title),
              fontWeight: 700,
              lineHeight: 1.08,
              marginTop: 16,
            }}
          >
            {title}
          </div>
          {line ? (
            <div
              style={{
                display: "flex",
                fontSize: 30,
                lineHeight: 1.35,
                color: SOFT,
                marginTop: 24,
              }}
            >
              {line}
            </div>
          ) : null}
        </div>
        <div style={{ display: "flex", fontSize: 26, color: SOFT }}>
          apparule.com
        </div>
      </div>
      {picture ? (
        content.round ? (
          <div
            style={{
              display: "flex",
              width: 560,
              alignItems: "center",
              justifyContent: "center",
            }}
          >
            {/* eslint-disable-next-line @next/next/no-img-element -- next/og draws plain img elements */}
            <img
              src={picture}
              width={400}
              height={400}
              alt=""
              style={{ borderRadius: 200, objectFit: "cover" }}
            />
          </div>
        ) : (
          // eslint-disable-next-line @next/next/no-img-element -- next/og draws plain img elements
          <img
            src={picture}
            width={560}
            height={630}
            alt=""
            style={{ objectFit: "cover" }}
          />
        )
      ) : null}
    </div>,
    {
      ...CARD_SIZE,
      headers: { "Cache-Control": CACHE },
    },
  );
  return slimmed(card);
}
