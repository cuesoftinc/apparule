// The quality-check rows of the upload dialog (Figma 07 Fix): what passed and
// what to retake, from the capture-qc.md codes the 422 envelope carries.
import {
  qcGuidance,
  QC_GUIDANCE,
  type QcFailCode,
} from "@/components/ui/QCHintChip";
import type { CapturePose } from "@/controllers/use-capture";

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

/**
 * Codes the upload gateway answers before the quality check runs: nothing was
 * checked for quality, so no row passes, and the gateway's own sentence is the
 * detail (flows/upload-gate.md: shown as given).
 */
const GATEWAY_CODES = new Set<QcFailCode>([
  "undecodable_image",
  "refused_unsafe",
]);

export function isGatewayCode(code: string): boolean {
  return isQcCode(code) && GATEWAY_CODES.has(code);
}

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
  front: "Front photo",
  side: "Side photo",
};

export function isQcCode(code: string): code is QcFailCode {
  return code in QC_GUIDANCE;
}

/** Rows for one failure: the accepted pose passes, the failing pose retakes. */
export function qcRows(failure: {
  code: string;
  pose: CapturePose;
  poses: CapturePose[];
  guidance?: string;
}): QcRow[] {
  if (!isQcCode(failure.code)) return [];
  const code = failure.code;
  const both = failure.poses.length > 1;
  const gateway = GATEWAY_CODES.has(code);
  const rows: QcRow[] = [];
  if (!both && !gateway && failure.pose === "side") {
    rows.push({
      key: "front-pass",
      status: "pass",
      title: "Whole body in frame",
      trailing: POSE_TRAILING.front,
    });
  }
  const retake = both ? "both photos" : `the ${failure.pose} photo`;
  rows.push({
    key: `${failure.pose}-fail`,
    status: "fail",
    title: QC_TITLE[code],
    detail:
      gateway && failure.guidance
        ? failure.guidance
        : COMPLETE_GUIDANCE.has(code)
          ? qcGuidance(code, failure.pose)
          : `${qcGuidance(code, failure.pose)}, then upload ${retake} again.`,
    trailing: both ? "Both photos" : POSE_TRAILING[failure.pose],
  });
  return rows;
}
