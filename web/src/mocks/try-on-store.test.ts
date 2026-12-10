// @vitest-environment node
// The Try On mock keeps the contract's shapes: garment_3d, the 202 then 200
// fit, 409 no_measurements, and the sketch lifecycle.
import { readFileSync } from "node:fs";
import path from "node:path";
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import {
  SKETCH_MAKING_MS,
  SKETCH_QUEUED_MS,
  attachSketch,
  createSketch,
  fit,
  MOCK_GLB,
  MOCK_RENDER,
  deleteRender,
  deletePortrait,
  latestPortrait,
  renderPortrait,
  listSketches,
  renderPicture,
  setTryOnConsent,
  tryOnConsent,
  resetTryOnMock,
  saveChoice,
  tryOnLook,
} from "./try-on-store";
import { getStore } from "./store";

const SHOPPER = "kiki.adeyemi";
const DESIGNER = "amara.designs";
const code = (fn: () => unknown) => {
  try {
    fn();
  } catch (e) {
    return (e as MockApiError).code;
  }
  return null;
};

beforeEach(() => resetTryOnMock());

describe("try-on mock", () => {
  it("serves garment_3d only for a try_on_ready post", () => {
    const ready = tryOnLook("post-ankara-gown", SHOPPER);
    expect(ready.garment_3d).toMatchObject({
      status: "ready",
      kind: "post",
      base_colour: expect.stringMatching(/^#[0-9a-f]{6}$/i),
    });
    expect(ready.fabrics.length).toBeGreaterThan(0);
    expect(tryOnLook("post-bridal-gown", SHOPPER).garment_3d).toBeNull();
    expect(tryOnLook("post-asooke-set", SHOPPER).fabrics).toEqual([]);
  });

  it("marks the same posts try_on_ready in the post payload", () => {
    expect(getStore().post("post-ankara-gown", SHOPPER).try_on_ready).toBe(
      true,
    );
    expect(getStore().post("post-bridal-gown", SHOPPER).try_on_ready).toBe(
      false,
    );
  });

  it("fits: 202 first, 200 with the body after; 404 without a garment", () => {
    expect(fit("post-ankara-gown", SHOPPER)).toEqual({ status: "processing" });
    expect(fit("post-ankara-gown", SHOPPER)).toMatchObject({
      status: "ready",
      body_included: true,
    });
    expect(code(() => fit("post-bridal-gown", SHOPPER))).toBe("not_found");
  });

  it("answers 409 no_measurements for an account with none", () => {
    expect(code(() => fit("post-ankara-gown", "mod.sarah"))).toBe(
      "no_measurements",
    );
  });

  it("saves only a fabric and colour the garment offers", () => {
    expect(
      saveChoice("post-ankara-gown", SHOPPER, {
        fabric_id: "satin",
        colour_id: null,
      }).fabric_id,
    ).toBe("satin");
    expect(tryOnLook("post-ankara-gown", SHOPPER).choice?.fabric_id).toBe(
      "satin",
    );
    expect(
      code(() =>
        saveChoice("post-ankara-gown", SHOPPER, {
          fabric_id: "nope",
          colour_id: null,
        }),
      ),
    ).toBe("validation_failed");
  });

  it("walks a sketch from queued to ready and attaches it to the designer's post", () => {
    const t0 = 1_000_000;
    const sketch = createSketch(
      DESIGNER,
      { image_key: "med-1", title: "Wrap dress" },
      t0,
    );
    expect(sketch.status).toBe("queued");
    expect(listSketches(DESIGNER, t0 + SKETCH_QUEUED_MS)[0]!.status).toBe(
      "processing",
    );
    expect(
      code(() => attachSketch(DESIGNER, "post-ankara-gown", sketch.id, t0)),
    ).toBe("conflict");
    const done = listSketches(DESIGNER, t0 + SKETCH_MAKING_MS)[0]!;
    expect(done).toMatchObject({
      status: "ready",
      glb_url: expect.any(String),
    });
    const own = getStore().posts.find(
      (p) => p.designer.username === DESIGNER && !p.try_on_ready,
    )!;
    attachSketch(DESIGNER, own.id, sketch.id, t0 + SKETCH_MAKING_MS);
    expect(tryOnLook(own.id, SHOPPER).garment_3d?.kind).toBe("sketch");
    expect(getStore().post(own.id, SHOPPER).try_on_ready).toBe(true);
  });

  it("refuses sketches to a non-designer and a failing title ends failed", () => {
    expect(code(() => listSketches(SHOPPER))).toBe("designer_required");
    const t0 = 5;
    createSketch(DESIGNER, { image_key: "m", title: "Will fail" }, t0);
    expect(listSketches(DESIGNER, t0 + SKETCH_MAKING_MS)[0]!.status).toBe(
      "failed",
    );
  });

  it("serves a body glb whose cloth material is named garment", () => {
    expect(MOCK_GLB).toBe("/dev-assets/chosen-garment.glb");
    expect(tryOnLook("post-ankara-gown", SHOPPER).garment_3d?.glb_url).toBe(
      MOCK_GLB,
    );
    const buf = readFileSync(path.join(process.cwd(), "public", MOCK_GLB));
    expect(buf.toString("ascii", 0, 4)).toBe("glTF");
    const jsonLength = buf.readUInt32LE(12);
    expect(buf.toString("ascii", 16, 20)).toBe("JSON");
    const json = JSON.parse(buf.toString("utf8", 20, 20 + jsonLength)) as {
      materials: { name?: string }[];
    };
    const names = json.materials.map((m) => m.name);
    expect(names.filter((n) => n === "garment")).toHaveLength(1);
    expect(names).not.toContain("cloth");
  });

  describe("render (R59)", () => {
    const ask = () =>
      renderPicture("post-ankara-gown", SHOPPER, {
        fabric_id: "satin",
        colour_id: null,
      });

    it("409 no_person without a vault session", () => {
      expect(
        code(() => renderPicture("post-ankara-gown", "mod.sarah", {})),
      ).toBe("no_person");
    });

    it("409 consent_required until the shopper answers, then photo or body", () => {
      expect(code(ask)).toBe("consent_required");
      setTryOnConsent(SHOPPER, true);
      expect(ask()).toEqual({ status: "rendering" });
      expect(ask()).toEqual({
        status: "ready",
        image_url: MOCK_RENDER,
        person_kind: "photo",
      });
      resetTryOnMock();
      setTryOnConsent(SHOPPER, false);
      ask();
      expect(ask()).toMatchObject({ person_kind: "body" });
    });

    it("a new choice renders again, and the look carries the last picture", () => {
      setTryOnConsent(SHOPPER, true);
      ask();
      ask();
      expect(tryOnLook("post-ankara-gown", SHOPPER).render).toEqual({
        status: "ready",
        image_url: MOCK_RENDER,
        person_kind: "photo",
      });
      expect(
        renderPicture("post-ankara-gown", SHOPPER, { fabric_id: "ankara" }),
      ).toEqual({ status: "rendering" });
    });

    it("delete removes the pictures; consent reads false until answered", () => {
      setTryOnConsent(SHOPPER, true);
      ask();
      ask();
      deleteRender("post-ankara-gown", SHOPPER);
      expect(tryOnLook("post-ankara-gown", SHOPPER).render).toBeNull();
      expect(ask()).toEqual({ status: "rendering" });
      resetTryOnMock();
      expect(tryOnConsent(SHOPPER)).toEqual({ try_on_photo_consent: false });
      expect(setTryOnConsent(SHOPPER, true)).toEqual({
        try_on_photo_consent: true,
      });
    });

    it("serves a labelled stand-in file, clearly not a real picture", () => {
      const svg = readFileSync(
        path.join(process.cwd(), "public", MOCK_RENDER),
        "utf8",
      );
      expect(svg).toContain("STAND-IN PICTURE");
      expect(svg).toContain("Not a real try-on");
    });
  });

  describe("portrait (R60)", () => {
    it("409 no_person without a vault session, 409 consent_required until allowed", () => {
      expect(code(() => renderPortrait("mod.sarah"))).toBe("no_person");
      expect(code(() => renderPortrait(SHOPPER))).toBe("consent_required");
      setTryOnConsent(SHOPPER, false);
      expect(code(() => renderPortrait(SHOPPER))).toBe("consent_required");
    });

    it("202 then 200 with the stand-in, kept as the latest until deleted", () => {
      setTryOnConsent(SHOPPER, true);
      expect(latestPortrait(SHOPPER)).toBeNull();
      expect(renderPortrait(SHOPPER)).toEqual({ status: "rendering" });
      expect(renderPortrait(SHOPPER)).toEqual({
        status: "ready",
        image_url: MOCK_RENDER,
        person_kind: "photo",
      });
      expect(latestPortrait(SHOPPER)).toMatchObject({ status: "ready" });
      deletePortrait(SHOPPER);
      expect(latestPortrait(SHOPPER)).toBeNull();
    });
  });
});
