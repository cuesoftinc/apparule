// Mock: /api/v1/me/measure/portrait (R60). GET the latest picture or null;
// POST 202 while rendering, then 200 with a labelled stand-in picture, 409
// no_person and consent_required; DELETE removes it (204).
import { actorUsername, handle, jsonResponse, noContent } from "@/mocks/http";
import {
  deletePortrait,
  latestPortrait,
  renderPortrait,
} from "@/mocks/try-on-store";

export async function GET(request: Request) {
  return handle(() => jsonResponse(latestPortrait(actorUsername(request))));
}

export async function POST(request: Request) {
  return handle(() => {
    const answer = renderPortrait(actorUsername(request));
    return jsonResponse(answer, answer.status === "ready" ? 200 : 202);
  });
}

export async function DELETE(request: Request) {
  return handle(() => {
    deletePortrait(actorUsername(request));
    return noContent();
  });
}
