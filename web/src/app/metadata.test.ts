// What every public page publishes about itself, per edition: titles, canonicals, link cards and structured data.
import type { Metadata } from "next";
import { isValidElement, type ReactElement, type ReactNode } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { publicAsset } from "@/lib/public-asset";
import { generateMetadata as docsMetadata } from "./docs/api/page";
import RootLayout, { generateMetadata as layoutMetadata } from "./layout";
import { generateMetadata as homeMetadata } from "./page";
import { generateMetadata as signInMetadata } from "./signin/page";

vi.mock("next/navigation", () => ({ useRouter: () => ({ push: vi.fn() }) }));

afterEach(() => vi.unstubAllEnvs());

type Props = { children?: ReactNode; [key: string]: unknown };

function* elements(node: ReactNode): Generator<ReactElement<Props>> {
  if (Array.isArray(node)) {
    for (const child of node) yield* elements(child);
    return;
  }
  if (!isValidElement<Props>(node)) return;
  yield node;
  yield* elements(node.props.children);
}

function jsonLd(): Record<string, unknown>[] {
  return [...elements(RootLayout({ children: null }))]
    .filter(
      (element) =>
        element.type === "script" &&
        element.props.type === "application/ld+json",
    )
    .map((element) => {
      const inner = element.props.dangerouslySetInnerHTML as { __html: string };
      return JSON.parse(inner.__html) as Record<string, unknown>;
    });
}

const EDITIONS = [
  {
    name: "open-source",
    edition: "open-source",
    origin: "https://apparule.cuesoft.io",
    foreign: /apparule\.com/,
    card: publicAsset("/og-image-open-source.png"),
  },
  {
    name: "commercial",
    edition: "",
    origin: "https://apparule.com",
    foreign: /apparule\.cuesoft\.io/,
    card: publicAsset("/og-image.png"),
  },
] as const;

const noQuery = { searchParams: Promise.resolve({}) };
const frenchQuery = { searchParams: Promise.resolve({ lang: "fr" }) };

const publicPages = async (): Promise<[string, string, Metadata][]> => [
  ["/", "Apparule — Where Fashion Walks", await homeMetadata(noQuery)],
  ["/signin", "Sign in — Apparule", signInMetadata()],
  ["/docs/api", "API reference — Apparule", docsMetadata()],
];

// Brand copy names no country, nationality or currency: the products are global.
// Search terms and the bare alternate name are matched as typed, so they keep no mark.

describe.each(EDITIONS)("the $name edition", (site) => {
  const setup = () => vi.stubEnv("NEXT_PUBLIC_EDITION", site.edition);

  it("takes its base url, canonical and card url from its own host", () => {
    setup();
    const layout = layoutMetadata();
    expect(String(layout.metadataBase)).toBe(`${site.origin}/`);
    expect(layout.alternates).toEqual({ canonical: "./" });
    expect(layout.openGraph).toMatchObject({
      url: site.origin,
      siteName: "Apparule",
      locale: "en_GB",
      type: "website",
    });
  });

  it("publishes one 1200 by 628 card, alt text included, and mirrors it to twitter", () => {
    setup();
    const layout = layoutMetadata();
    expect(layout.openGraph).toMatchObject({
      images: [{ url: site.card, width: 1200, height: 628 }],
    });
    const [image] = (layout.openGraph as { images: { alt: string }[] }).images;
    expect(image.alt).toMatch(/^Apparule/);
    expect(layout.twitter).toMatchObject({
      card: "summary_large_image",
      site: "@cuesoftinc",
      creator: "@cuesoftinc",
    });
    // No images entry: Next copies openGraph.images, so the two never disagree.
    expect(layout.twitter).not.toHaveProperty("images");
  });

  it("lets Google show large previews and full snippets", () => {
    setup();
    expect(layoutMetadata().robots).toMatchObject({
      index: true,
      follow: true,
      googleBot: {
        index: true,
        follow: true,
        "max-image-preview": "large",
        "max-snippet": -1,
      },
    });
  });

  it("gives the landing, sign-in and the API reference their own title, canonical and cards", async () => {
    setup();
    for (const [path, title, meta] of await publicPages()) {
      expect(meta.title, path).toBe(title);
      expect(meta.description, path).toBeTruthy();
      expect(meta.alternates?.canonical, path).toBe(path);
      expect(meta.openGraph, path).toMatchObject({
        title,
        description: meta.description,
        url: path === "/" ? site.origin : `${site.origin}${path}`,
        siteName: "Apparule",
        locale: "en_GB",
        images: [{ url: site.card, width: 1200, height: 628 }],
      });
      expect(meta.twitter, path).toMatchObject({
        card: "summary_large_image",
        title,
        description: meta.description,
      });
    }
  });

  it("names no other host anywhere in its metadata or structured data", async () => {
    setup();
    const all = JSON.stringify([
      layoutMetadata(),
      (await publicPages()).map(([, , meta]) => meta),
      jsonLd(),
    ]);
    expect(all).not.toMatch(site.foreign);
  });
});

describe("hreflang on the landing", () => {
  it("lists every language and x-default, and each address is its own canonical", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const english = await homeMetadata(noQuery);
    expect(english.alternates).toEqual({
      canonical: "/",
      languages: {
        en: "/",
        fr: "/?lang=fr",
        pt: "/?lang=pt",
        sw: "/?lang=sw",
        ar: "/?lang=ar",
        "x-default": "/",
      },
    });
    const french = await homeMetadata(frenchQuery);
    expect(french.alternates?.canonical).toBe("/?lang=fr");
    expect(french.alternates?.languages).toEqual(english.alternates?.languages);
    expect(french.openGraph).toMatchObject({
      locale: "fr_FR",
      url: "https://apparule.cuesoft.io/?lang=fr",
    });
  });

  it("falls back to English for a language it does not have", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const meta = await homeMetadata({
      searchParams: Promise.resolve({ lang: "de" }),
    });
    expect(meta.alternates?.canonical).toBe("/");
  });
});

describe("a self-hosted deployment on its own host", () => {
  it("takes every url from NEXT_PUBLIC_SITE_URL", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://atelier.example");
    const all = JSON.stringify([
      layoutMetadata(),
      (await publicPages()).map(([, , meta]) => meta),
      jsonLd(),
    ]);
    expect(all).toContain("https://atelier.example");
    expect(all).not.toMatch(/apparule\.com/);
    expect(all).not.toContain('"https://apparule.cuesoft.io"');
  });
});
