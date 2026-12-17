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

describe("every QC code has its own guidance copy (flows/vault.md §5)", () => {
  it("each code reads a distinct, non-empty line on both poses", () => {
    const lines = ALL_CODES.map((code) => qcGuidance(code, "front"));
    expect(lines.every((l) => l.trim().length > 10)).toBe(true);
    expect(new Set(lines).size).toBe(ALL_CODES.length);
    for (const code of ALL_CODES)
      expect(qcGuidance(code, "side").trim().length).toBeGreaterThan(10);
  });

  it.each(ALL_CODES)("the chip for %s shows that code's line", (code) => {
    render(<QCHintChip code={code} pose="front" />);
    expect(screen.getByRole("status")).toHaveTextContent(
      qcGuidance(code, "front"),
    );
  });
});
