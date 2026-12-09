import { describe, expect, it } from "vitest";
import { isQcCode, qcRows } from "./qc-rows";

describe("qcRows for a client's capture", () => {
  it("names the client, never your", () => {
    const rows = qcRows(
      { code: "arms_position", pose: "side", poses: ["side"] },
      "Zainab",
    );
    expect(rows[1]).toMatchObject({
      title: "Arms are hiding Zainab’s waist line",
      detail:
        "Let their arms hang relaxed at their sides, then upload the side photo again.",
    });
    const unread = qcRows(
      { code: "not_measurable", pose: "front", poses: ["front", "side"] },
      "Zainab",
    );
    expect(unread[0].title).toBe("We couldn't read Zainab’s body");
    expect(unread[0].detail).toContain("their measurements");
    expect(JSON.stringify(unread)).not.toMatch(/\byour\b/i);
  });
});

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

  it("a photo the safety check refused shows the gateway's sentence and claims no check passed", () => {
    const sentence =
      "This photo can't be used for measuring. It may show nudity, violence or hateful symbols. Retake it in fitted clothes.";
    const rows = qcRows({
      code: "refused_unsafe",
      pose: "side",
      poses: ["side"],
      guidance: sentence,
    });
    // The gateway refused before the quality check: nothing passed it.
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({
      status: "fail",
      title: "It didn't pass the safety check",
      detail: sentence,
      trailing: "Side photo",
    });
    expect(sentence.startsWith(rows[0]!.title)).toBe(false);
  });

  it("every code the gateway answers before QC passes no row", () => {
    for (const code of ["refused_unsafe", "undecodable_image"]) {
      const rows = qcRows({ code, pose: "side", poses: ["side"] });
      expect(rows.filter((row) => row.status === "pass")).toEqual([]);
    }
    // A quality code on the side photo keeps the accepted front row.
    const blurry = qcRows({ code: "blurry", pose: "side", poses: ["side"] });
    expect(blurry.filter((row) => row.status === "pass")).toHaveLength(1);
  });

  it("an unknown code gives no rows and is not a QC code", () => {
    expect(isQcCode("pipeline_busy")).toBe(false);
    expect(isQcCode("blurry")).toBe(true);
    expect(
      qcRows({ code: "pipeline_busy", pose: "front", poses: ["front"] }),
    ).toEqual([]);
  });
});
