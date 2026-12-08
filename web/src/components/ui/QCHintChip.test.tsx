import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import {
  QCHintChip,
  QC_GUIDANCE,
  QC_GUIDANCE_SIDE,
  qcGuidance,
  type QcFailCode,
} from "./QCHintChip";

const ALL_CODES = Object.keys(QC_GUIDANCE) as QcFailCode[];

describe("QCHintChip (§8.2b)", () => {
  it("covers the full capture-qc.md §1–2 code set (×13, incl. not_side_profile and not_measurable) and the gate's safety refusal", () => {
    expect(ALL_CODES).toHaveLength(14);
    expect(ALL_CODES).toContain("not_side_profile");
    expect(ALL_CODES).toContain("not_measurable");
    expect(ALL_CODES).toContain("refused_unsafe");
  });

  it.each(ALL_CODES)("renders the canonical guidance line for %s", (code) => {
    render(<QCHintChip code={code} />);
    const chip = screen.getByRole("status");
    expect(chip).toHaveAttribute("data-code", code);
    expect(chip).toHaveTextContent(QC_GUIDANCE[code]);
  });

  it("carries the flows/vault.md copy verbatim", () => {
    expect(QC_GUIDANCE.no_body).toBe("Make sure your whole body is visible");
    expect(QC_GUIDANCE.too_far).toBe("Move closer — fill more of the frame");
    expect(QC_GUIDANCE.camera_tilt).toBe("Hold the phone upright");
    expect(QC_GUIDANCE.not_measurable).toBe(
      "We couldn't read your measurements — retake in fitted clothes, arms slightly away, plain background",
    );
    expect(QC_GUIDANCE.not_side_profile).toBe(
      "Turn your right side to the camera",
    );
    expect(QC_GUIDANCE.refused_unsafe).toBe(
      "This photo can't be used for measuring. It may show nudity, violence or hateful symbols. Retake it in fitted clothes.",
    );
  });

  it("arms_position guidance is per pose (capture-qc.md §2 pose-2 delta)", () => {
    expect(qcGuidance("arms_position", "front")).toBe(
      "Keep arms slightly away from your body",
    );
    expect(qcGuidance("arms_position", "side")).toBe(
      "Let your arms hang relaxed at your sides",
    );
    expect(QC_GUIDANCE_SIDE.arms_position).toBe(
      "Let your arms hang relaxed at your sides",
    );
    render(<QCHintChip code="arms_position" pose="side" />);
    expect(screen.getByRole("status")).toHaveTextContent(
      "Let your arms hang relaxed at your sides",
    );
  });
});

describe("QC code parity across the stack", () => {
  const repo = resolve(process.cwd(), "..");
  const schema = JSON.parse(
    readFileSync(resolve(repo, "api/common/contract/defs.schema.json"), "utf8"),
  ) as {
    $defs: { qc_code: { enum: string[] }; gate_outcome: { enum: string[] } };
  };
  // pipeline_busy is a session that never finished, not a failed photo; the
  // upload gate's safety refusal is the one gate outcome a capture can get.
  const photoCodes = [
    ...schema.$defs.qc_code.enum.filter((c) => c !== "pipeline_busy"),
    ...schema.$defs.gate_outcome.enum.filter((c) => c === "refused_unsafe"),
  ];

  it("the gate's safety refusal is a contract outcome", () => {
    expect(photoCodes).toContain("refused_unsafe");
  });

  it("the chip's codes are the contract's photo codes", () => {
    expect([...ALL_CODES].sort()).toEqual([...photoCodes].sort());
  });

  it("the Flutter chip enum lists the same wire names", () => {
    const dart = readFileSync(
      resolve(repo, "mobile/flutter/lib/src/core/ui/qc_hint_chip.dart"),
      "utf8",
    );
    const wires = [...dart.matchAll(/^ {2}\w+\(\s*'([a-z_]+)',/gm)].map(
      (m) => m[1],
    );
    expect(wires.sort()).toEqual([...photoCodes].sort());
  });
});
