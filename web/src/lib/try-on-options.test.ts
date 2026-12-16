import { describe, expect, it } from "vitest";
import { parseLook } from "@/models/repositories/try-on-repo";
import {
  FABRIC_PRESETS,
  ORIGINAL_COLOUR_ID,
  SOFT_PALETTE,
  colourOptions,
  fabricOptions,
  garmentLookFor,
} from "./try-on-options";

const garment = { base_colour: "#C9A14A" };

describe("try-on options", () => {
  it("offers As Pictured first, then the six presets, when the look lists none", () => {
    const fabrics = fabricOptions(parseLook({ post_id: "p" }));
    expect(fabrics.map((f) => f.name)).toEqual([
      "As Pictured",
      "Plain Cotton",
      "Satin",
      "Velvet",
      "Lace",
      "Linen",
      "Matte Wax Print",
    ]);
    expect(fabrics.every((f) => !f.fromLook)).toBe(true);
  });

  it("uses the designer's fabrics, drawn like the preset of the same name", () => {
    const fabrics = fabricOptions(
      parseLook({
        post_id: "p",
        fabrics: [
          { id: "sat", name: "Satin" },
          { id: "x", name: "Mystery" },
        ],
      }),
    );
    expect(fabrics.map((f) => f.fromLook)).toEqual([false, true, true]);
    expect(fabrics[0]!.id).toBe("as-pictured");
    expect(fabrics[1]!.surface).toEqual(
      FABRIC_PRESETS.find((p) => p.name === "Satin")!.surface,
    );
    expect(fabrics[2]!.surface).toEqual(FABRIC_PRESETS[0]!.surface);
  });

  it("As Pictured leaves the glb's own material alone", () => {
    const [asPictured] = fabricOptions(parseLook({ post_id: "p" }));
    const look = garmentLookFor(asPictured!, {
      id: ORIGINAL_COLOUR_ID,
      name: "Original",
      hex: "#000000",
      fromLook: false,
    });
    expect(look).toEqual({
      colour: null,
      roughness: null,
      sheen: null,
      sheenRoughness: null,
      normalScale: null,
    });
  });

  it("gives the garment's own colour first, then eight soft colours", () => {
    const colours = colourOptions(parseLook({ post_id: "p" }), garment);
    expect(colours).toHaveLength(9);
    expect(SOFT_PALETTE).toHaveLength(8);
    expect(colours[0]).toMatchObject({
      id: ORIGINAL_COLOUR_ID,
      name: "Original",
      hex: "#C9A14A",
    });
  });

  it("uses the designer's colours after Original when the look has them", () => {
    const colours = colourOptions(
      parseLook({
        post_id: "p",
        colours: [{ id: "rose", name: "Rose", tone: "rose" }],
      }),
      garment,
    );
    expect(colours.map((c) => c.name)).toEqual(["Original", "Rose"]);
    expect(colours[1]!.fromLook).toBe(true);
  });

  it("keeps the glb's colour for Original and tints for any other", () => {
    const fabric = FABRIC_PRESETS[1]!;
    const [original, next] = colourOptions(
      parseLook({ post_id: "p" }),
      garment,
    );
    expect(garmentLookFor(fabric, original!).colour).toBeNull();
    expect(garmentLookFor(fabric, next!).colour).toBe(next!.hex);
  });
});
