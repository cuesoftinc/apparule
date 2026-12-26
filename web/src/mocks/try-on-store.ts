// TEST_MODE Try On: the 3D garment of a post, the fit to the shopper's body
// and the designer's garment sketches, in the shapes the API contract gives.
// A module singleton like the main store; the sample glb is the landing's body
// with its cloth material renamed `garment`, so the live retint finds it.
import { publicAsset } from "@/lib/public-asset";
import type {
  FitAnswer,
  PersonKind,
  RenderAnswer,
  Garment3d,
  GarmentSketch,
  SketchInput,
  TryOnLook,
} from "@/models";
import { uuid } from "@/lib/uuid";
import { bodyLookOf } from "./body-look";
import { MockApiError } from "./http";
import { getStore } from "./store";

export const MOCK_GLB = publicAsset("/dev-assets/chosen-garment.glb");
/** A labelled stand-in for the diffusion picture: public/dev-assets. */
export const MOCK_RENDER = publicAsset("/dev-assets/try-on-render-standin.svg");
const BASE_COLOUR = "#C9A14A";

/** Sketch status by age: in line for 3 s, making for 4 s, then ready. */
export const SKETCH_QUEUED_MS = 3_000;
export const SKETCH_MAKING_MS = 7_000;

interface SketchRow {
  id: string;
  owner: string;
  title: string;
  image_key: string;
  created: number;
}

interface State {
  fitCalls: Map<string, number>;
  choices: Map<string, { fabric_id: string | null; colour_id: string | null }>;
  sketches: SketchRow[];
  attached: Map<string, string>;
  /** Asks per viewer, post and choice, then the latest picture per viewer and post. */
  renderCalls: Map<string, number>;
  renders: Map<string, { image_url: string; person_kind: PersonKind }>;
  /** Absent until the shopper answers the one-time question. */
  consent: Map<string, boolean>;
  /** The Measure portrait: asks so far, and the latest picture, per viewer. */
  portraitCalls: Map<string, number>;
  portraits: Map<string, { image_url: string; person_kind: PersonKind }>;
}

const g = globalThis as { __apparuleTryOn?: State };
function state(): State {
  return (g.__apparuleTryOn ??= {
    fitCalls: new Map(),
    choices: new Map(),
    sketches: [],
    attached: new Map(),
    renderCalls: new Map(),
    renders: new Map(),
    consent: new Map(),
    portraitCalls: new Map(),
    portraits: new Map(),
  });
}

/** Test hook: back to the seeded state. */
export function resetTryOnMock(): void {
  g.__apparuleTryOn = undefined;
}

const DESIGNED_LOOKS: Record<string, Pick<TryOnLook, "fabrics" | "colours">> = {
  "post-ankara-gown": {
    fabrics: [
      { id: "ankara", name: "Ankara" },
      { id: "satin", name: "Satin" },
    ],
    colours: [
      { id: "indigo", name: "Indigo", tone: "indigo" },
      { id: "rose", name: "Rose", tone: "rose" },
      { id: "sage", name: "Sage", tone: "sage" },
    ],
  },
};

/** A look whose 3D garment is still waiting its turn (Try On reads it again, then offers Check Again). */
export const TRY_ON_QUEUED = new Set(["post-bridal-gown"]);

function garmentOf(postId: string, ready: boolean): Garment3d | null {
  const attached = state().attached.get(postId);
  if (!attached && TRY_ON_QUEUED.has(postId)) {
    return {
      status: "queued",
      kind: "post",
      glb_url: null,
      preview_url: null,
      wearer: null,
      base_colour: BASE_COLOUR,
    };
  }
  if (!ready && !attached) return null;
  return {
    status: "ready",
    kind: attached ? "sketch" : "post",
    glb_url: MOCK_GLB,
    preview_url: null,
    // The API's Garment3D wearer is female, male or null.
    wearer: "female",
    base_colour: BASE_COLOUR,
  };
}

export function tryOnLook(postId: string, viewer: string): TryOnLook {
  const post = getStore().post(postId, viewer);
  const designed = DESIGNED_LOOKS[postId];
  const garment = garmentOf(postId, post.try_on_ready === true);
  const picture = state().renders.get(`${viewer}:${postId}`);
  return {
    post_id: post.id,
    title: post.caption.split(/[.\n]/)[0]!.slice(0, 60),
    designer: {
      id: post.designer.id,
      username: post.designer.username,
      display_name: post.designer.display_name,
      avatar_url: post.designer.avatar_url ?? null,
      verified: post.designer.verified ?? false,
    },
    city: post.designer.city ?? "",
    fabrics: designed?.fabrics ?? [],
    colours: designed?.colours ?? [],
    size_label: "Made to measure",
    size_note: "",
    lead_days: post.turnaround_days,
    price:
      post.base_price_cents === null
        ? null
        : { amount_minor: post.base_price_cents, currency: post.currency },
    render_url: null,
    choice: state().choices.get(`${viewer}:${postId}`) ?? null,
    render: picture ? { status: "ready", ...picture } : null,
    garment_3d: garment && {
      ...garment,
      preview_url: post.media[0]?.url ?? null,
    },
    takes_requests: post.base_price_cents !== null,
  };
}

/** The first fit of a look answers 202 (fitting), the next 200. */
export function fit(postId: string, viewer: string): FitAnswer {
  const look = tryOnLook(postId, viewer);
  if (look.garment_3d?.status !== "ready") {
    throw new MockApiError("not_found", "No ready garment for this post", 404);
  }
  const hasMeasurements = getStore()
    .sessionsFor(viewer)
    .some((s) => s.status === "complete");
  if (!hasMeasurements) {
    throw new MockApiError(
      "no_measurements",
      "Add your measurements to try this on",
      409,
    );
  }
  const key = `${viewer}:${postId}`;
  const calls = state().fitCalls.get(key) ?? 0;
  state().fitCalls.set(key, calls + 1);
  if (calls === 0) return { status: "processing" };
  return { status: "ready", glb_url: MOCK_GLB, body_included: true };
}

/**
 * POST /posts/{id}/try-on/render: the first ask for a choice answers 202
 * (rendering), the next 200 with the stand-in picture; 409 no_person without
 * a complete vault session (next capture_photo) or, without the photo consent,
 * without a chosen body look (next choose_look); then their photo (allowed) or
 * their 3D body (never asked, or Not Now). 404 garment_not_ready until the
 * look's 3D garment is ready.
 */
export function renderPicture(
  postId: string,
  viewer: string,
  choice: { fabric_id?: string | null; colour_id?: string | null },
): RenderAnswer {
  if (tryOnLook(postId, viewer).garment_3d?.status !== "ready") {
    throw new MockApiError(
      "garment_not_ready",
      "This look has no 3D garment yet",
      404,
    );
  }
  const hasPerson = getStore()
    .sessionsFor(viewer)
    .some((s) => s.status === "complete");
  if (!hasPerson) {
    throw new MockApiError(
      "no_person",
      "Add your measurements to see yourself in this look",
      409,
      { next: "capture_photo" },
    );
  }
  // Without the photo consent (never asked, or Not Now) the body stands in, as the API does, and only once its
  // look is chosen; Try On is never refused with consent_required (only the portrait is, docs/api.md).
  const consent = state().consent.get(viewer) === true;
  if (!consent && !bodyLookOf(viewer, "neutral").skin_tone_chosen) {
    throw new MockApiError(
      "no_person",
      "Choose your body look to see yourself in this look",
      409,
      { next: "choose_look" },
    );
  }
  const key = `${viewer}:${postId}:${choice.fabric_id ?? ""}:${choice.colour_id ?? ""}`;
  const calls = state().renderCalls.get(key) ?? 0;
  state().renderCalls.set(key, calls + 1);
  if (calls === 0) return { status: "rendering" };
  const picture = {
    image_url: MOCK_RENDER,
    person_kind: consent ? ("photo" as const) : ("body" as const),
  };
  state().renders.set(`${viewer}:${postId}`, picture);
  return { status: "ready", ...picture };
}

/** DELETE /posts/{id}/try-on/render: the viewer's pictures of the look are gone. */
export function deleteRender(postId: string, viewer: string): void {
  tryOnLook(postId, viewer);
  state().renders.delete(`${viewer}:${postId}`);
  for (const key of [...state().renderCalls.keys()]) {
    if (key.startsWith(`${viewer}:${postId}:`)) state().renderCalls.delete(key);
  }
}

/**
 * POST /me/measure/portrait (R60): 409 no_person without a complete vault
 * session, 409 consent_required until the shopper answers, then 202 and 200
 * with the stand-in picture (their photo; always a photo, never the body).
 */
export function renderPortrait(viewer: string): RenderAnswer {
  const hasPhoto = getStore()
    .sessionsFor(viewer)
    .some((s) => s.status === "complete");
  if (!hasPhoto) {
    throw new MockApiError(
      "no_person",
      "No front photo to make a portrait from",
      409,
      { next: "capture_photo" },
    );
  }
  if (state().consent.get(viewer) !== true) {
    throw new MockApiError(
      "consent_required",
      "Your OK is needed before your photo is sent",
      409,
    );
  }
  const calls = state().portraitCalls.get(viewer) ?? 0;
  state().portraitCalls.set(viewer, calls + 1);
  if (calls === 0) return { status: "rendering" };
  const picture = { image_url: MOCK_RENDER, person_kind: "photo" as const };
  state().portraits.set(viewer, picture);
  return { status: "ready", ...picture };
}

/** GET /me/measure/portrait: the latest picture or null. */
export function latestPortrait(viewer: string) {
  const picture = state().portraits.get(viewer);
  return picture ? { status: "ready" as const, ...picture } : null;
}

/** DELETE /me/measure/portrait. */
export function deletePortrait(viewer: string): void {
  state().portraits.delete(viewer);
  state().portraitCalls.delete(viewer);
}

export function setTryOnConsent(viewer: string, allowed: boolean) {
  state().consent.set(viewer, allowed);
  return { try_on_photo_consent: allowed, updated_at: CONSENT_ANSWERED_AT };
}

/** When the mock records an answer; `updated_at` is null until the first. */
const CONSENT_ANSWERED_AT = "2026-12-01T09:00:00Z";

/** GET /me/try-on-consent: an unanswered question reads as false, with no `updated_at`. */
export function tryOnConsent(viewer: string) {
  const answer = state().consent.get(viewer);
  return {
    try_on_photo_consent: answer === true,
    updated_at: answer === undefined ? null : CONSENT_ANSWERED_AT,
  };
}

export function saveChoice(
  postId: string,
  viewer: string,
  choice: { fabric_id: string | null; colour_id: string | null },
) {
  const look = tryOnLook(postId, viewer);
  const fabrics = new Set(look.fabrics.map((f) => f.id));
  const colours = new Set(look.colours.map((c) => c.id));
  if (
    (choice.fabric_id && !fabrics.has(choice.fabric_id)) ||
    (choice.colour_id && !colours.has(choice.colour_id))
  ) {
    throw new MockApiError(
      "validation_failed",
      "That fabric or colour is not offered",
      422,
    );
  }
  state().choices.set(`${viewer}:${postId}`, choice);
  return { ...choice, saved_at: new Date().toISOString() };
}

function requireDesigner(username: string) {
  if (!getStore().accountByUsername(username).designer.enabled) {
    throw new MockApiError(
      "designer_required",
      "Sketch to 3D is for designer accounts",
      403,
    );
  }
}

function sketchView(row: SketchRow, now: number): GarmentSketch {
  const age = now - row.created;
  const failed = /fail/i.test(row.title);
  const status: GarmentSketch["status"] =
    age < SKETCH_QUEUED_MS
      ? "queued"
      : failed
        ? "failed"
        : age < SKETCH_MAKING_MS
          ? "processing"
          : "ready";
  return {
    id: row.id,
    title: row.title,
    status,
    preview_url: `/api/mock/v1/media/${row.image_key}`,
    glb_url: status === "ready" ? MOCK_GLB : null,
    base_colour: status === "ready" ? BASE_COLOUR : null,
  };
}

export function createSketch(
  owner: string,
  input: Partial<SketchInput>,
  now = Date.now(),
): GarmentSketch {
  requireDesigner(owner);
  if (!input.image_key || !input.title?.trim()) {
    throw new MockApiError(
      "validation_failed",
      "image_key and title are required",
      422,
    );
  }
  const row: SketchRow = {
    id: `sk-${uuid()}`,
    owner,
    title: input.title.trim(),
    image_key: input.image_key,
    created: now,
  };
  state().sketches.unshift(row);
  return sketchView(row, now);
}

export function listSketches(owner: string, now = Date.now()): GarmentSketch[] {
  requireDesigner(owner);
  return state()
    .sketches.filter((s) => s.owner === owner)
    .map((s) => sketchView(s, now));
}

export function attachSketch(
  owner: string,
  postId: string,
  sketchId: string,
  now = Date.now(),
): void {
  requireDesigner(owner);
  const post = getStore().post(postId, owner);
  if (post.designer.username !== owner) {
    throw new MockApiError("forbidden", "That post is not yours", 403);
  }
  const row = state().sketches.find(
    (s) => s.id === sketchId && s.owner === owner,
  );
  if (!row) throw new MockApiError("not_found", "Sketch not found", 404);
  if (sketchView(row, now).status !== "ready") {
    throw new MockApiError("conflict", "The sketch is not ready yet", 409);
  }
  state().attached.set(postId, sketchId);
  const stored = getStore().posts.find((p) => p.id === postId);
  if (stored) stored.try_on_ready = true;
}
