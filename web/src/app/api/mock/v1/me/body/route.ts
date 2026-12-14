// Mock: GET /api/v1/me/body — the 3D body of the viewer's newest saved session
// with a waist; the sample body stands in for the fitted glb. The sex is the
// account's body choice (else its template) and the look the saved choices over that sex's defaults.
import { bodyLookOf } from "@/mocks/body-look";
import { bodyChoiceOf } from "@/models/entities/account";
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { landingAsset, publicAsset } from "@/lib/public-asset";

/** The sample body of each choice: the landing's chosen woman, and the same look on a man and on the unisex body. */
const SAMPLE_BODY = {
  women: landingAsset("/landing/models/chosen.glb"),
  men: publicAsset("/dev-assets/body-men.glb"),
  neutral: publicAsset("/dev-assets/body-neutral.glb"),
} as const;

export async function GET(request: Request) {
  return handle(() => {
    const username = actorUsername(request);
    const store = getStore();
    const sex = bodyChoiceOf(store.me(username));
    const look = bodyLookOf(username, sex);
    const session = store
      .sessionsFor(username)
      .find(
        (s) =>
          (s.status === "complete" || s.status === "pending_save") &&
          s.measurements.some((m) => m.name === "waist"),
      );
    if (!session) return jsonResponse({ status: "no_measurements", sex, look });
    const key = [session.id, sex, look.hair, look.hair_colour, look.skin_tone];
    return jsonResponse({
      status: "ready",
      model_url: SAMPLE_BODY[sex],
      key: key.join("-"),
      session_id: session.id,
      measured_at: session.created_at,
      sex,
      look,
    });
  });
}
