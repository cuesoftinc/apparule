// Mock: GET /api/v1/me/body — the 3D body of the viewer's newest saved session
// with a waist; the sample body stands in for the fitted glb. The sex is the
// account's template and the look the saved choices over that sex's defaults.
import { bodyLookOf } from "@/mocks/body-look";
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() => {
    const username = actorUsername(request);
    const store = getStore();
    const sex = store.me(username).measurement_template ?? "neutral";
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
      model_url: "/landing/models/chosen.glb",
      key: key.join("-"),
      session_id: session.id,
      measured_at: session.created_at,
      sex,
      look,
    });
  });
}
