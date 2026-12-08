/** api/common/contract/moderation.verdict.schema.json. */
export type GateKind =
  "post" | "video" | "show" | "product" | "avatar" | "attachment" | "capture";

export type GateOutcome =
  "allowed" | "refused_not_fashion" | "refused_unsure" | "refused_unsafe";

export interface GateItem {
  index: number;
  media: "image" | "video";
  frames: number;
  outcome: GateOutcome;
  fashion_score: number | null;
  unsafe_scores: Record<string, number>;
}

export interface Verdict {
  decision_id: string;
  outcome: GateOutcome;
  reason: string | null;
  message: string | null;
  gate_kind: GateKind;
  checks: Array<"fashion" | "safety">;
  model_version: string;
  policy_version: string;
  index: number | null;
  items: GateItem[];
}
