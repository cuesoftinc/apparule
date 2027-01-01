// R9: the text Copy for Swaves writes, in the shape Swaves' paste reader reads.
import { describe, expect, it } from "vitest";
import type { Measurement } from "@/models";
import { swavesPasteText } from "./swaves-paste";
import { SWAVES_ROUND_TRIPS } from "./swaves-paste.fixtures";

const m = (name: string, value_cm: number): Measurement => ({
  id: `m-${name}`,
  session_id: "sess-1",
  name,
  value_cm,
  source: "pipeline",
  confidence: null,
});

const measures = (values: Record<string, number>): Measurement[] =>
  Object.entries(values).map(([name, cm]) => m(name, cm));

describe("swavesPasteText", () => {
  it("writes a Template line and one line per measure in centimetres", () => {
    expect(
      swavesPasteText(
        [m("shoulder", 40), m("bust", 92.5), m("waist", 74)],
        "cm",
        "women",
      ),
    ).toBe(
      [
        "Template: Women",
        "Shoulder: 40.0 cm",
        "Bust: 92.5 cm",
        "Waist: 74.0 cm",
      ].join("\n"),
    );
  });

  it("writes inches to one decimal with the unit on every line", () => {
    const text = swavesPasteText(
      [m("shoulder", 42.5), m("shoulder_to_bust_point", 26)],
      "in",
      "women",
    );
    expect(text).toBe(
      [
        "Template: Women",
        "Shoulder: 16.7 in",
        "Shoulder to Bust Point: 10.2 in",
      ].join("\n"),
    );
  });

  it("writes the men's template with Swaves' own labels", () => {
    expect(
      swavesPasteText(
        [m("neck", 40.5), m("chest", 100), m("trouser_inseam", 78)],
        "cm",
        "men",
      ),
    ).toBe(
      [
        "Template: Men",
        "Chest: 100.0 cm",
        "Trouser Inseam: 78.0 cm",
        "Neck: 40.5 cm",
      ].join("\n"),
    );
  });

  it("leaves out a measure not taken and one Swaves has no field for", () => {
    const text = swavesPasteText(
      [m("bust", 92), m("hip", 98), m("posture_score", 3)],
      "cm",
      "women",
    );
    expect(text).toBe(["Template: Women", "Bust: 92.0 cm"].join("\n"));
  });

  it("falls to the template that holds the measures when the one asked has none", () => {
    expect(swavesPasteText([m("chest", 100)], "cm", "women")).toBe(
      ["Template: Men", "Chest: 100.0 cm"].join("\n"),
    );
  });

  it("reads the template from the measures when none is given", () => {
    expect(swavesPasteText([m("bust", 92)], "cm")).toContain("Template: Women");
    expect(swavesPasteText([m("chest", 100), m("neck", 40)], "cm")).toContain(
      "Template: Men",
    );
  });

  it("writes nothing when no measure has a Swaves field", () => {
    expect(swavesPasteText([m("posture_score", 3)], "cm", "women")).toBe("");
    expect(swavesPasteText([], "in")).toBe("");
  });

  it("puts a unit on every measure line", () => {
    for (const { text } of SWAVES_ROUND_TRIPS) {
      const [, ...lines] = text.split("\n");
      for (const line of lines) expect(line).toMatch(/: \d+\.\d (cm|in)$/);
    }
  });
});

describe("round trip fixtures (Swaves' own reader, recorded)", () => {
  it.each(SWAVES_ROUND_TRIPS)(
    "$name: the formatter writes the recorded text",
    ({ measuresCm, unit, template, text }) => {
      expect(swavesPasteText(measures(measuresCm), unit, template)).toBe(text);
    },
  );

  it.each(SWAVES_ROUND_TRIPS.filter(({ unit }) => unit === "cm"))(
    "$name: Swaves fills every written measure with its exact centimetres",
    ({ measuresCm, filledCm }) => {
      for (const [key, cm] of Object.entries(filledCm)) {
        expect(measuresCm[key]).toBe(cm);
      }
    },
  );
});

// The line and header patterns of Swaves' reader (swaves-website src/lib/measurement-paste.ts).
const SWAVES_LINE =
  /^\s*[-*•]?\s*([A-Za-z][A-Za-z _/&-]*?)\s*[:=\-–]?\s*(\d+(?:[.,]\d+)?)\s*(cm|centimet\w*|in|inch\w*|")?\s*$/i;
const SWAVES_HEADER = /^\s*(template|fit|unit)s?\s*[:=]\s*(.+?)\s*$/i;

describe("the text against Swaves' reader patterns", () => {
  const some = [
    { ...m("shoulder", 43.1), less_certain: true },
    m("bust", 92),
    { ...m("trouser_length", 101.6), less_certain: true, to_floor: true },
  ];

  it("a less certain value never reaches Swaves", () => {
    expect(swavesPasteText(some, "cm", "women")).toBe(
      ["Template: Women", "Bust: 92.0 cm"].join("\n"),
    );
  });

  it("people read every value, and Swaves' reader takes only the plain ones", () => {
    const lines = swavesPasteText(some, "cm", "women", true).split("\n");
    expect(lines).toHaveLength(5);
    expect(lines).toContain("Shoulder: 43.1 cm *");
    expect(lines.filter((line) => SWAVES_LINE.test(line))).toEqual([
      "Bust: 92.0 cm",
    ]);
    expect(lines.filter((line) => SWAVES_HEADER.test(line))).toEqual([
      "Template: Women",
    ]);
  });

  it.each(["cm", "in"] as const)(
    "every %s line is read as a labelled value with its own unit",
    (unit) => {
      const text = swavesPasteText(
        measures({ shoulder: 42.5, bust: 92, waist: 74, trouser_length: 100 }),
        unit,
        "women",
      );
      const [header, ...lines] = text.split("\n");
      expect(SWAVES_HEADER.exec(header!)?.slice(1, 3)).toEqual([
        "Template",
        "Women",
      ]);
      expect(lines).toHaveLength(4);
      for (const line of lines) {
        const read = SWAVES_LINE.exec(line);
        expect(read?.[3]).toBe(unit);
        expect(read?.[1]).toMatch(/^[A-Za-z ]+$/);
      }
    },
  );
});
