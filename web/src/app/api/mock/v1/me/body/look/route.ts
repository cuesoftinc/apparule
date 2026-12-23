// Mock: GET and PUT /api/v1/me/body/look — the hair, hair colour and skin tone the 3D body wears.
import { bodyLookOf, saveBodyLook } from "@/mocks/body-look";
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { MockApiError } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import {
  HAIR_COLOURS,
  HAIR_STYLES,
  SKIN_TONES,
  WRAP_COLOURS,
} from "@/components/body-viewer/bodyLook";
import type { BodyLookInput } from "@/models/entities/body-model";

const FIELDS: Record<keyof BodyLookInput, string[]> = {
  hair: HAIR_STYLES.map((h) => h.id),
  hair_colour: [...HAIR_COLOURS, ...WRAP_COLOURS].map((c) => c.id),
  skin_tone: SKIN_TONES.map((t) => t.id),
};

// GET /api/v1/me/body/look: the look alone; it starts no body build.
export async function GET(request: Request) {
  return handle(async () => {
    const username = actorUsername(request);
    const sex = getStore().me(username).measurement_template ?? "neutral";
    return jsonResponse(bodyLookOf(username, sex));
  });
}

export async function PUT(request: Request) {
  return handle(async () => {
    const username = actorUsername(request);
    const input = await readJson<BodyLookInput>(request);
    for (const [field, allowed] of Object.entries(FIELDS)) {
      const value = input[field as keyof BodyLookInput];
      if (value !== undefined && !allowed.includes(value)) {
        throw new MockApiError("validation_failed", `Invalid ${field}`, 422);
      }
    }
    saveBodyLook(username, input);
    const sex = getStore().me(username).measurement_template ?? "neutral";
    return jsonResponse(bodyLookOf(username, sex));
  });
}
