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
//  - an upload that skips uploadWithTicket, where photos are shrunk.
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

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
});
