// Mock: GET/POST /api/v1/me/sessions — the vault IS the self-customer's
// sessions (data-model §6.1). POST accepts JSON manual sessions (web manual
// entry, MI-13 — no height: input_height_cm is null for method manual) or
// multipart two-photo uploads (B4 upload path, M-10/M-12: image_front +
// image_side + input_height_cm; per-pose QC failure codes reproducible via
// designated fixture file names); Idempotency-Key honored (flows/vault.md
// upload contract — both images ride one request with one key).
import {
  actorUsername,
  handle,
  jsonResponse,
  MockApiError,
  paginate,
  readJson,
} from "@/mocks/http";
import { getStore } from "@/mocks/store";

/**
 * Designated fixture names for what the gateway and api/common answer before
 * QC: a capture limit and an upload pause (429), a safety check that is starting (503 on the
 * first send of a key, then measured) and one that stays down (503), and
 * photos whose measuring failed ("pipeline_busy": the first key that sends
 * them gets a failed session, and so does every replay of that key, as
 * api/common answers it; a new key is measured).
 */
const startedOnce = new Set<string>();
const failedMeasuring = new Map<string, string>();
const SAFETY_DOWN = {
  reason: "moderation_unavailable",
  retry_after: 30,
};

function gatewayFixture(names: string, key: string | null) {
  if (names.includes("rate_limited")) {
    throw new MockApiError(
      "rate_limited",
      "Daily upload limit reached. Try again in 5 hours.",
      429,
    );
  }
  if (names.includes("uploads_paused")) {
    throw new MockApiError(
      "uploads_paused",
      "Several of your uploads were turned away, so uploads are paused for now. Try again in 42 minutes.",
      429,
    );
  }
  if (names.includes("pipeline_busy")) {
    const failedKey = failedMeasuring.get(names) ?? key ?? names;
    failedMeasuring.set(names, failedKey);
    if ((key ?? names) === failedKey) {
      throw new MockApiError(
        "pipeline_busy",
        "Measuring took too long — try again",
        503,
      );
    }
  }
  const starting = names.includes("safety_starting");
  if (
    names.includes("safety_down") ||
    (starting && !startedOnce.has(key ?? names))
  ) {
    if (starting) startedOnce.add(key ?? names);
    throw new MockApiError(
      "service_unavailable",
      "Uploads are temporarily unavailable; try again shortly",
      503,
      SAFETY_DOWN,
    );
  }
}

export async function GET(request: Request) {
  return handle(() => {
    const sessions = getStore().sessionsFor(actorUsername(request));
    return jsonResponse(paginate(sessions, new URL(request.url)));
  });
}

interface ManualBody {
  method?: string;
  measurements?: { name: string; value_cm: number }[];
  input_height_cm?: number;
  input_weight_kg?: number;
}

export async function POST(request: Request) {
  return handle(async () => {
    const store = getStore();
    const actor = actorUsername(request);
    const key = request.headers.get("idempotency-key");

    // Two-photo upload path — multipart image_front + image_side +
    // input_height_cm (api.md §2, M-10).
    if (request.headers.get("content-type")?.includes("multipart/form-data")) {
      const form = await request.formData().catch(() => {
        throw new MockApiError(
          "validation_failed",
          "Body must be multipart form data",
          422,
        );
      });
      const imageFront = form.get("image_front");
      const imageSide = form.get("image_side");
      if (!(imageFront instanceof File) || !(imageSide instanceof File)) {
        throw new MockApiError(
          "validation_failed",
          "image_front and image_side files are required",
          422,
        );
      }
      gatewayFixture(`${imageFront.name} ${imageSide.name}`.toLowerCase(), key);
      const height = Number(form.get("input_height_cm"));
      const weightField = form.get("input_weight_kg");
      const weight = weightField === null ? null : Number(weightField);
      const session = store.idempotent(
        key ? `${actor}:POST/me/sessions:${key}` : null,
        `${imageFront.name}:${imageSide.name}:${height}:${weight}`,
        () =>
          store.createCaptureSession(actor, {
            input_height_cm: height,
            input_weight_kg: weight,
            filenameFront: imageFront.name,
            filenameSide: imageSide.name,
          }),
      );
      return jsonResponse(session, 201);
    }

    const body = await readJson<ManualBody>(request);
    const session = store.idempotent(
      key ? `${actor}:POST/me/sessions:${key}` : null,
      JSON.stringify(body),
      () =>
        store.createManualSession(actor, {
          measurements: body.measurements ?? [],
          input_height_cm: body.input_height_cm,
          input_weight_kg: body.input_weight_kg,
        }),
    );
    return jsonResponse(session, 201);
  });
}
