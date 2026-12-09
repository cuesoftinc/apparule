// The quality-check rows of the upload dialog (Figma 07 Fix): what passed and
// what to retake, from the capture-qc.md codes the 422 envelope carries.
import {
  qcGuidance,
  QC_GUIDANCE,
  type QcFailCode,
} from "@/components/ui/QCHintChip";
import type { CapturePose } from "@/controllers/use-capture";
import { N_ } from "@/i18n/marker";

const QC_TITLE: Record<QcFailCode, string> = {
  no_body: "We can't see you",
  multiple_bodies: "More than one person in frame",
  partial_body: "Whole body not in frame",
  undecodable_image: "That photo couldn't be read",
  low_resolution: "The photo is too small",
  poor_lighting: "The light is too harsh",
  blurry: "The photo is blurry",
  not_frontal: "Not facing the camera",
  not_side_profile: "Not a side view",
  camera_tilt: "The camera is tilted",
  arms_position: "Arms are hiding your waist line",
  too_far: "Too far from the camera",
  not_measurable: "We couldn't read your body",
  refused_unsafe: "It didn't pass the safety check",
};

/** The titles that say "you" or "your", naming the client instead. */
function clientTitle(code: QcFailCode, who: string): string | undefined {
  switch (code) {
    case "no_body":
      return `We can't see ${who}`;
    case "arms_position":
      return `Arms are hiding ${who}’s waist line`;
    case "not_measurable":
      return `We couldn't read ${who}’s body`;
    default:
      return undefined;
  }
}

/** The guidance lines that say "you" or "your", for a client's capture. */
function clientGuidance(code: QcFailCode, pose: CapturePose): string {
  switch (code) {
    case "no_body":
      return "Make sure their whole body is visible";
    case "multiple_bodies":
      return "Make sure they're alone in frame";
    case "not_side_profile":
      return "Turn their right side to the camera";
    case "arms_position":
      return pose === "side"
        ? "Let their arms hang relaxed at their sides"
        : "Keep arms slightly away from their body";
    case "not_measurable":
      return "We couldn't read their measurements — retake in fitted clothes, arms slightly away, plain background";
    default:
      return qcGuidance(code, pose);
  }
}

/**
 * Codes the upload gateway answers before the quality check runs: nothing was
 * checked for quality, so no row passes, and the gateway's own sentence is the
 * detail (flows/upload-gate.md: shown as given).
 */
const GATEWAY_CODES = new Set<QcFailCode>([
  "undecodable_image",
  "refused_unsafe",
]);

/** Codes whose guidance already says what to retake, so no suffix is added. */
const COMPLETE_GUIDANCE = new Set<QcFailCode>([
  "not_measurable",
  "refused_unsafe",
]);

export interface QcRow {
  key: string;
  status: "pass" | "fail";
  title: string;
  detail?: string;
  trailing: string;
}

const POSE_TRAILING: Record<CapturePose, string> = {
  front: N_("Front photo"),
  side: N_("Side photo"),
};

export function isQcCode(code: string): code is QcFailCode {
  return code in QC_GUIDANCE;
}

/** Rows for one failure: the accepted pose passes, the failing pose retakes. */
export function qcRows(
  failure: {
    code: string;
    pose: CapturePose;
    poses: CapturePose[];
    guidance?: string;
  },
  who?: string,
): QcRow[] {
  if (!isQcCode(failure.code)) return [];
  const code = failure.code;
  const both = failure.poses.length > 1;
  const gateway = GATEWAY_CODES.has(code);
  const rows: QcRow[] = [];
  if (!both && !gateway && failure.pose === "side") {
    rows.push({
      key: "front-pass",
      status: "pass",
      title: N_("Whole body in frame"),
      trailing: POSE_TRAILING.front,
    });
  }
  const guidance = who
    ? clientGuidance(code, failure.pose)
    : qcGuidance(code, failure.pose);
  const retake = both ? "both photos" : `the ${failure.pose} photo`;
  rows.push({
    key: `${failure.pose}-fail`,
    status: "fail",
    title: who ? (clientTitle(code, who) ?? QC_TITLE[code]) : QC_TITLE[code],
    detail:
      gateway && failure.guidance
        ? failure.guidance
        : COMPLETE_GUIDANCE.has(code)
          ? guidance
          : `${guidance}, then upload ${retake} again.`,
    trailing: both ? "Both photos" : POSE_TRAILING[failure.pose],
  });
  return rows;
}
