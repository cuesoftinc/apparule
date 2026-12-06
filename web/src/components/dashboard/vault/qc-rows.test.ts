import { describe, expect, it } from "vitest";
import { isQcCode, qcRows } from "./qc-rows";

describe("qcRows", () => {
  it("passes the front photo and asks for the side photo again", () => {
    const rows = qcRows({
      code: "arms_position",
      pose: "side",
      poses: ["side"],
    });
    expect(rows).toEqual([
      expect.objectContaining({
        status: "pass",
        title: "Whole body in frame",
        trailing: "Front photo",
      }),
      expect.objectContaining({
        status: "fail",
        title: "Arms are hiding your waist line",
        detail:
          "Let your arms hang relaxed at your sides, then upload the side photo again.",
        trailing: "Side photo",
      }),
    ]);
  });

  it("a front failure is the only row: the side is not checked yet", () => {
    const rows = qcRows({ code: "blurry", pose: "front", poses: ["front"] });
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({
      status: "fail",
      title: "The photo is blurry",
      trailing: "Front photo",
    });
  });

  it("a refusal about both photos names both and keeps its own sentence", () => {
    const rows = qcRows({
      code: "not_measurable",
      pose: "front",
      poses: ["front", "side"],
    });
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ trailing: "Both photos" });
    expect(rows[0]!.detail).toMatch(/^We couldn't read your measurements/);
  });

  it("an unknown code gives no rows and is not a QC code", () => {
    expect(isQcCode("pipeline_busy")).toBe(false);
    expect(isQcCode("blurry")).toBe(true);
    expect(
      qcRows({ code: "pipeline_busy", pose: "front", poses: ["front"] }),
    ).toEqual([]);
  });
});
