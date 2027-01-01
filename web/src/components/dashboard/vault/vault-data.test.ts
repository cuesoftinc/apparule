import { describe, expect, it } from "vitest";
import type { Measurement, MeasurementSession } from "@/models";
import {
  currentMeasurements,
  isCorrection,
  latestByName,
  typedValues,
  sessionReads,
  withTyped,
} from "./vault-data";

const row = (
  id: string,
  name: string,
  value_cm: number,
  source: Measurement["source"] = "pipeline",
): Measurement => ({
  id,
  session_id: "s",
  name,
  value_cm,
  source,
  confidence: source === "pipeline" ? 0.9 : null,
});

const session = (
  id: string,
  created_at: string,
  measurements: Measurement[],
): MeasurementSession => ({
  id,
  customer_id: "acc",
  method: "mediapipe_2d_v2",
  input_height_cm: 168,
  status: "complete",
  measurements,
  pipeline_meta: {},
  created_at,
});

describe("sessionReads", () => {
  it("keeps the scan's read as the original once a correction is appended", () => {
    const reads = sessionReads(
      session("s", "2026-12-01T10:00:00Z", [
        row("a", "waist", 74),
        row("b", "bust", 92),
        row("c", "waist", 76.5, "manual_correction"),
      ]),
    );
    expect(reads.map((r) => r.name)).toEqual(["waist", "bust"]);
    expect(reads[0]!.current.value_cm).toBe(76.5);
    expect(isCorrection(reads[0]!.current)).toBe(true);
    expect(reads[0]!.original?.value_cm).toBe(74);
    expect(reads[1]!.current.value_cm).toBe(92);
    expect(reads[1]!.original).toBeNull();
  });

  it("the latest of several corrections is the value in use", () => {
    const [read] = sessionReads(
      session("s", "2026-12-01T10:00:00Z", [
        row("a", "waist", 74),
        row("b", "waist", 75, "manual_correction"),
        row("c", "waist", 76, "manual_correction"),
      ]),
    );
    expect(read!.current.value_cm).toBe(76);
    expect(read!.original?.value_cm).toBe(74);
  });

  it("counts a corrected measure once", () => {
    const list = currentMeasurements(
      session("s", "2026-12-01T10:00:00Z", [
        row("a", "waist", 74),
        row("b", "waist", 76, "manual_correction"),
      ]),
    );
    expect(list).toHaveLength(1);
  });
});

describe("latestByName", () => {
  it("takes the corrected value of the newest session that has the measure", () => {
    const newest = session("new", "2026-12-05T10:00:00Z", [
      row("a", "waist", 74),
      row("b", "waist", 76, "manual_correction"),
    ]);
    const older = session("old", "2026-11-01T10:00:00Z", [
      row("c", "waist", 70),
      row("d", "hip", 100),
    ]);
    const values = latestByName([newest, older]);
    expect(values.get("waist")?.value_cm).toBe(76);
    expect(values.get("waist")?.source).toBe("manual_correction");
    expect(values.get("hip")?.value_cm).toBe(100);
  });
});

describe("less certain photo readings", () => {
  const scan = session("scan", "2026-12-05T10:00:00Z", [
    { ...row("a", "shoulder", 35), less_certain: true },
    row("b", "bust", 92),
    { ...row("c", "waist", 78), less_certain: true },
    row("d", "waist", 83, "manual_correction"),
  ]);
  const typed = {
    ...session("typed", "2026-11-01T10:00:00Z", [
      row("e", "shoulder", 44),
      row("f", "bust", 90),
      { ...row("g", "trouser_length", 104), to_floor: true },
    ]),
    method: "manual" as const,
  };

  it("leave an older typed value on show, and stand where there is none", () => {
    const values = latestByName([scan, typed]);
    expect(values.get("shoulder")?.value_cm).toBe(44);
    expect(values.get("waist")?.value_cm).toBe(83);
    expect(latestByName([scan]).get("shoulder")?.value_cm).toBe(35);
  });

  it("the form opens with every typed value, also one a later photo reads", () => {
    expect(typedValues([scan, typed])).toEqual({
      cm: { waist: 83, shoulder: 44, bust: 90, trouser_length: 104 },
      toFloor: ["trouser_length"],
      at: "2026-11-01T10:00:00Z",
    });
  });

  it("leaves out a photo reading a typed set only repeats, and finds the older typed value under it", () => {
    const set = (created_at: string, measurements: Measurement[]) => ({
      method: "manual",
      created_at,
      measurements,
    });
    const repeated = set("2026-12-20T10:00:00Z", [
      { ...row("a", "shoulder", 43.1), less_certain: true },
      row("b", "hip", 98),
    ]);
    const older = set("2026-12-01T10:00:00Z", [row("c", "shoulder", 41)]);
    expect(typedValues([repeated]).cm).toEqual({ hip: 98 });
    expect(typedValues([repeated, older]).cm).toEqual({
      hip: 98,
      shoulder: 41,
    });
  });
});

describe("withTyped", () => {
  it("puts the typed value in place of a less certain reading, and keeps one nobody typed over", () => {
    const shoulder = { ...row("a", "shoulder", 38.5), less_certain: true };
    const thigh = { ...row("b", "thigh", 58.2), less_certain: true };
    const typed = {
      ...session("t", "2026-12-20T10:00:00Z", [row("c", "shoulder", 41)]),
      method: "manual" as const,
    };
    const [first, second] = withTyped([shoulder, thigh], [typed]);
    expect(first.value_cm).toBe(41);
    expect(first.less_certain).toBeUndefined();
    expect(second).toBe(thigh);
  });
});
