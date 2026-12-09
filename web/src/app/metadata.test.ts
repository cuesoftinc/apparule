// What every public page publishes about itself, per edition: titles, canonicals, link cards and structured data.
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import type { Metadata } from "next";
import { isValidElement, type ReactElement, type ReactNode } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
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

function strings(value: unknown, skip: ReadonlySet<string>): string[] {
  if (typeof value === "string") return [value];
  if (Array.isArray(value)) return value.flatMap((item) => strings(item, skip));
  if (value && typeof value === "object")
    return Object.entries(value).flatMap(([key, item]) =>
      skip.has(key) ? [] : strings(item, skip),
    );
  return [];
}

const EDITIONS = [
  {
    name: "open-source",
    edition: "open-source",
    origin: "https://apparule.cuesoft.io",
    foreign: /apparule\.com/,
    card: "/og-image-open-source.png",
  },
  {
    name: "commercial",
    edition: "",
    origin: "https://apparule.com",
    foreign: /apparule\.cuesoft\.io/,
    card: "/og-image.png",
  },
] as const;

const publicPages = (): [string, string, Metadata][] => [
  ["/", "Apparule — Where Fashion Walks", homeMetadata()],
  ["/signin", "Sign in — Apparule", signInMetadata()],
  ["/docs/api", "API reference — Apparule", docsMetadata()],
];

// Brand copy names no country, nationality or currency: the products are global.
const PLACE_OR_MONEY =
  /\b(Nigeria|Nigerian|Lagos|Ghana|Kenya|Africa|African|United States|America|American|United Kingdom|Britain|British|naira|dollars?|pounds?|euros?)\b/i;
// Search terms and the bare alternate name are matched as typed, so they keep no mark.
const UNMARKED = new Set(["keywords", "alternateName"]);
const UNMARKED_MARK = /\bCueLABS(?!™)/;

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

  it("gives the landing, sign-in and the API reference their own title, canonical and cards", () => {
    setup();
    for (const [path, title, meta] of publicPages()) {
      expect(meta.title, path).toBe(title);
      expect(meta.description, path).toBeTruthy();
      expect(meta.alternates, path).toEqual({ canonical: path });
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

  it("names no other host anywhere in its metadata or structured data", () => {
    setup();
    const all = JSON.stringify([
      layoutMetadata(),
      publicPages().map(([, , meta]) => meta),
      jsonLd(),
    ]);
    expect(all).not.toMatch(site.foreign);
  });

  it("names no country, nationality or currency", () => {
    setup();
    const found = [
      ...strings(layoutMetadata(), new Set()),
      ...publicPages().flatMap(([, , meta]) => strings(meta, new Set())),
      ...jsonLd().flatMap((node) => strings(node, new Set())),
    ].filter((text) => PLACE_OR_MONEY.test(text));
    expect(found).toEqual([]);
  });

  it("carries ™ on every CueLABS mark", () => {
    setup();
    const found = [
      ...strings(layoutMetadata(), UNMARKED),
      ...publicPages().flatMap(([, , meta]) => strings(meta, UNMARKED)),
      ...jsonLd().flatMap((node) => strings(node, UNMARKED)),
    ].filter((text) => UNMARKED_MARK.test(text));
    expect(found).toEqual([]);
  });

  it("describes Cuesoft as the organisation, with the family profiles and the year it began", () => {
    setup();
    const organization = jsonLd().find((node) => "sameAs" in node);
    expect(organization).toMatchObject({
      "@type": "Organization",
      name: "Cuesoft",
      url: "https://cuesoft.io",
      foundingDate: "2017",
    });
    expect((organization?.sameAs as string[]).slice(0, 5)).toEqual([
      "https://github.com/cuesoftinc",
      "https://linkedin.com/company/cuesoft",
      "https://x.com/cuesoftinc",
      "https://instagram.com/cuesoftinc",
      "https://facebook.com/cuesoft",
    ]);
    expect(organization).not.toHaveProperty("areaServed");
  });
});

describe("the open-source edition's structured data", () => {
  it("describes open-source software by CueLABS, MIT licensed, with its repository", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const licence = readFileSync(resolve("../LICENSE"), "utf8");
    expect(licence.startsWith("MIT License")).toBe(true);
    const code = jsonLd().find(
      (node) => node["@type"] === "SoftwareSourceCode",
    );
    expect(code).toMatchObject({
      name: "Apparule",
      url: "https://apparule.cuesoft.io",
      codeRepository: "https://github.com/cuesoftinc/apparule",
      license: "https://opensource.org/licenses/MIT",
      author: { "@type": "Organization", name: "CueLABS™" },
      publisher: { name: "Cuesoft" },
    });
    expect(jsonLd().map((node) => node["@type"])).toEqual([
      "SoftwareSourceCode",
      "Organization",
    ]);
  });
});

describe("the commercial edition's structured data", () => {
  it("describes a product by Cuesoft and quotes no price", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const product = jsonLd().find(
      (node) => node["@type"] === "SoftwareApplication",
    );
    expect(product).toMatchObject({
      name: "Apparule",
      url: "https://apparule.com",
      publisher: { name: "Cuesoft" },
    });
    expect(product).not.toHaveProperty("offers");
    expect(product).not.toHaveProperty("codeRepository");
  });
});

describe("a self-hosted deployment on its own host", () => {
  it("takes every url from NEXT_PUBLIC_SITE_URL", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://atelier.example");
    const all = JSON.stringify([
      layoutMetadata(),
      publicPages().map(([, , meta]) => meta),
      jsonLd(),
    ]);
    expect(all).toContain("https://atelier.example");
    expect(all).not.toMatch(/apparule\.com/);
    expect(all).not.toContain('"https://apparule.cuesoft.io"');
  });
});
