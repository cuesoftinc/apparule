// The one light of every 3D body on the web: the Measure body (Body3D) and the
// Try On body (TryOnBodyStage) are both drawn by BodyViewer with this HDRI, and
// BodyViewer's scene (bodyScene.ts) fixes the exposure, tone mapping and
// shadow, so the same person looks the same in both. A test fails the build if
// a second studio light appears in the app.
import { landingAsset } from "@/lib/public-asset";

export const BODY_HDRI_URL = landingAsset("/landing/models/studio.hdr");
