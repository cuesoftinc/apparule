// What the measured caption boxes (fashion-caption-boxes.json) depend on: the caption copy of every event for the measured day and the caption's markup and font settings in the component. Node only (tests and the measure script).
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { dateLine, eventLocation, slideshowEvents } from "./fashion-events";

const COMPONENT = join(__dirname, "../components/home/FashionCalendar.tsx");

/** The pieces of the component that set the caption's size: the font, the caption box classes and the Caption function. */
export function captionFontSettings(): string {
  const source = readFileSync(COMPONENT, "utf8");
  const feet = readFileSync(join(__dirname, "walker-feet.ts"), "utf8");
  const piece = (from: string, to: string): string => {
    const start = source.indexOf(from);
    const end = source.indexOf(to, start);
    if (start < 0 || end < 0) {
      throw new Error(`caption source markers moved: ${from} .. ${to}`);
    }
    return source.slice(start, end);
  };
  return [
    piece("const grotesk = Space_Grotesk(", "const ASSET_DIR"),
    piece("const CAPTION_BOX =", "// The scrim is a gradient"),
    piece("function Caption(", "function Meta("),
    // the room she leaves the caption from lg
    readFileSync(join(__dirname, "caption-clearance.ts"), "utf8"),
    feet.slice(feet.indexOf("export const WALKER_BODY")),
  ].join("\n");
}

/** Hash of the copy shown on the stage on `today`, in slideshow order, and of the caption's font settings. */
export function captionBoxesHash(today: string): string {
  const copy = slideshowEvents(today).map((event) => [
    event.name,
    eventLocation(event),
    dateLine(event, today),
  ]);
  return createHash("sha256")
    .update(JSON.stringify({ today, copy, font: captionFontSettings() }))
    .digest("hex");
}
