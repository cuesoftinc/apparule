// @vitest-environment node
// Every picture is fetched at its slot's size and every photo is shrunk
// before upload (docs/flows/image-delivery.md). These checks read the source
// and fail the build when a screen goes around that:
//  - a next/image or Picture tag with no `sizes` and no width and height;
//  - a raw <img> with a computed src and no width and height or srcSet,
//    unless it says what it is: data-image-size="local" (a file the person
//    just picked, never fetched), "static" (a bundled asset) or "full" (a
//    picture shown at its own size, such as the photo lightbox);
//  - a post picture (`media[...]`) drawn without its ladder (`variants`);
//  - an upload that skips uploadWithTicket, where photos are shrunk;
//  - a srcset width that is not the file's real width: every `*.w<N>.*` file
//    in public/ is N px wide, and next/image's config widths are the demo
//    pool's files (a mislabelled candidate makes the browser pick wrong).
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import sharp from "sharp";
import { describe, expect, it } from "vitest";
import { VARIANT_WIDTHS } from "./demo-image-loader";

const ROOT = join(__dirname, "..");

function sources(dir = ROOT): string[] {
  const out: string[] = [];
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) out.push(...sources(path));
    else if (/\.tsx?$/.test(name) && !/\.test\.tsx?$/.test(name))
      out.push(path);
  }
  return out;
}

/** Each JSX opening tag `<name ...>` in source, braces balanced. */
function tags(source: string, name: string): { tag: string; line: number }[] {
  const out: { tag: string; line: number }[] = [];
  const open = new RegExp(`<${name}(?=[\\s>/])`, "g");
  for (const match of source.matchAll(open)) {
    let depth = 0;
    let end = match.index;
    for (; end < source.length; end++) {
      const c = source[end];
      if (c === "{") depth++;
      else if (c === "}") depth--;
      else if (c === ">" && depth === 0) break;
    }
    out.push({
      tag: source.slice(match.index, end + 1),
      line: source.slice(0, match.index).split("\n").length,
    });
  }
  return out;
}

const has = (tag: string, attr: string) =>
  new RegExp(`\\s${attr}[=\\s/>]`).test(tag);

const files = sources().map((path) => ({
  rel: relative(ROOT, path),
  text: readFileSync(path, "utf8"),
}));

const jsx = files.filter(({ rel }) => rel.endsWith(".tsx"));

describe("image delivery", () => {
  it("finds the sources", () => {
    expect(files.length).toBeGreaterThan(100);
  });

  it("every next/image and Picture names the size it is drawn at", () => {
    const found: string[] = [];
    for (const { rel, text } of jsx) {
      const names = [
        ...(text.includes('from "next/image"') ? ["Image"] : []),
        ...(text.includes("Picture") ? ["Picture"] : []),
      ];
      for (const name of names)
        for (const { tag, line } of tags(text, name)) {
          const sized =
            has(tag, "sizes") || (has(tag, "width") && has(tag, "height"));
          if (!sized && !tag.includes("{...")) found.push(`${rel}:${line}`);
        }
    }
    expect(found).toEqual([]);
  });

  it("every raw img with a computed src is sized or says why not", () => {
    const found: string[] = [];
    for (const { rel, text } of jsx)
      for (const { tag, line } of tags(text, "img")) {
        const src = /\ssrc=(\{|")/.exec(tag);
        if (!src || src[1] === '"') continue; // a literal bundled path
        if (/\ssrc=\{`\/[^$]/.test(tag)) continue; // a bundled template path
        // a bundled path or template with its content hash (src/lib/public-asset.ts)
        if (/\ssrc=\{(public|landing)Asset\(\s*["`]\/[^$]/.test(tag)) continue;
        const sized =
          (has(tag, "width") && has(tag, "height")) || has(tag, "srcSet");
        const said = /data-image-size="(local|static|full)"/.test(tag);
        if (!sized && !said) found.push(`${rel}:${line}`);
      }
    expect(found).toEqual([]);
  });

  it("a post picture is drawn with its ladder", () => {
    const found: string[] = [];
    for (const { rel, text } of jsx)
      for (const name of ["Image", "Picture", "GridTile"])
        for (const { tag, line } of tags(text, name)) {
          const postPicture = /\ssrc=\{[^}]*media\[[^}]*\.url/.test(tag);
          if (postPicture && !has(tag, "variants"))
            found.push(`${rel}:${line}`);
        }
    expect(found).toEqual([]);
  });

  it("uploads go through uploadWithTicket, which shrinks photos", () => {
    const ticketed = files
      .filter(({ text }) => /["']Upload-Ticket["']\s*:/.test(text))
      .map(({ rel }) => rel);
    expect(ticketed).toEqual(["models/repositories/upload.ts"]);
    const upload = files.find(
      ({ rel }) => rel === "models/repositories/upload.ts",
    )!.text;
    expect(upload).toMatch(
      /MEASUREMENT_FIELDS\.has\(field\)\s*\?\s*file\s*:\s*await shrinkOnce\(file\)/,
    );
  });

  it("every sized file in public/ is as wide as its name says", async () => {
    const pub = join(ROOT, "..", "public");
    const sized: string[] = [];
    const walk = (dir: string) => {
      for (const name of readdirSync(dir)) {
        const path = join(dir, name);
        if (statSync(path).isDirectory()) walk(path);
        else if (/\.w\d+\.(webp|avif|jpe?g|png)$/.test(name)) sized.push(path);
      }
    };
    walk(pub);
    expect(sized.length).toBeGreaterThan(50);
    const wrong: string[] = [];
    for (const path of sized) {
      const named = Number(/\.w(\d+)\.\w+$/.exec(path)![1]);
      const { width } = await sharp(path).metadata();
      if (width !== named) wrong.push(`${relative(pub, path)}: ${width}px`);
    }
    expect(wrong).toEqual([]);
  });

  it("next/image labels candidates with the demo pool's real widths", () => {
    const config = readFileSync(join(ROOT, "..", "next.config.ts"), "utf8");
    const list = (key: string) =>
      (
        /\[([\d,\s]*)\]/.exec(config.slice(config.indexOf(`${key}:`)))?.[1] ??
        ""
      )
        .split(",")
        .map(Number)
        .filter(Boolean);
    const widths = [...list("imageSizes"), ...list("deviceSizes")].sort(
      (a, b) => a - b,
    );
    expect(widths).toEqual(VARIANT_WIDTHS);
  });
});
