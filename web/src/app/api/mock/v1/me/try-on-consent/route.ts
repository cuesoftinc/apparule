// Mock: GET and PUT /api/v1/me/try-on-consent {try_on_photo_consent}.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { setTryOnConsent, tryOnConsent } from "@/mocks/try-on-store";

export async function GET(request: Request) {
  return handle(() => jsonResponse(tryOnConsent(actorUsername(request))));
}

export async function PUT(request: Request) {
  return handle(async () => {
    const body = await readJson<{ try_on_photo_consent?: boolean }>(request);
    return jsonResponse(
      setTryOnConsent(
        actorUsername(request),
        body.try_on_photo_consent === true,
      ),
    );
  });
}
