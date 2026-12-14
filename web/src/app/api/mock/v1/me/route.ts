// Mock: GET/PATCH /api/v1/me (api.md §2 — resolve/update the caller).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";
import { getStore } from "@/mocks/store";
import type {
  NotificationPrefs,
  PrivacyPrefs,
  ProfileLocation,
} from "@/models";

export async function GET(request: Request) {
  return handle(() => {
    const username = actorUsername(request);
    return jsonResponse({
      ...getStore().me(username),
      roles: getModelsStore().rolesOf(username),
    });
  });
}

export async function PATCH(request: Request) {
  return handle(async () => {
    const patch = await readJson<{
      username?: string;
      display_name?: string;
      bio?: string;
      profile_location?: ProfileLocation | null;
      notification_prefs?: Partial<NotificationPrefs>;
      privacy_prefs?: Partial<PrivacyPrefs>;
      measurement_template?: "women" | "men";
      body_choice?: "women" | "men" | "neutral";
      body_step_skipped?: true;
      measurement_unit?: "cm" | "in";
      avatar_media_id?: string | null;
    }>(request);
    return jsonResponse(getStore().updateMe(actorUsername(request), patch));
  });
}
