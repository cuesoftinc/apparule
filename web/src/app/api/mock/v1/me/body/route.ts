// Mock: GET /api/v1/me/body — the 3D body of the viewer's newest saved session
// with a waist; the sample body stands in for the fitted glb.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getStore } from "@/mocks/store";

export async function GET(request: Request) {
  return handle(() => {
    const session = getStore()
      .sessionsFor(actorUsername(request))
      .find(
        (s) =>
          (s.status === "complete" || s.status === "pending_save") &&
          s.measurements.some((m) => m.name === "waist"),
      );
    if (!session) return jsonResponse({ status: "no_measurements" });
    return jsonResponse({
      status: "ready",
      model_url: "/landing/models/amara.glb",
      key: session.id,
      session_id: session.id,
      measured_at: session.created_at,
    });
  });
}
