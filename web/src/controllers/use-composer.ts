"use client";

// Composer controller (B5): up to 10 photos kept on the device until Publish,
// drag-reorder, the details form, Save Draft, and a publish that uploads the
// photos with one progress, stops at the first refusal of the upload gate, and
// lands the post at the top of the feed.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api";
import { inputToMinor } from "@/lib/format";
import {
  GATE_REFUSALS,
  postsRepo,
  type TagSuggestion,
} from "@/models/repositories/posts-repo";
import { modelTagsRepo } from "@/models/repositories/models-repo";
import {
  uploadFailure,
  uploadProblem,
  warmUploadGate,
} from "@/models/repositories/upload";
import type { ModelSummary } from "@/models/entities/modelling";
import type { Post } from "@/models";
import { uuid } from "@/lib/uuid";
import { composerDraftKey } from "@/lib/composer-draft";
import { registerUnsavedWork } from "@/lib/unsaved-work";
import {
  isAudience,
  normaliseTag,
  TAG_VOCABULARY,
  type PostAudience,
  type TagVocabulary,
} from "@/lib/post-tags";
import { N_, tNow } from "@/i18n/marker";

/**
 * Why the upload gate refused a photo (docs/flows/upload-gate.md). `message`
 * is the gateway's plain sentence. Only an unsure photo can be sent for
 * review; `review` tracks that request.
 */
export interface ComposerRefusal {
  message: string;
  appealToken: string | null;
  review: "idle" | "asking" | "sent" | "failed";
}

export interface ComposerPhoto {
  /** Local identity for reorder and remove. */
  localId: string;
  file: File;
  /** Object URL for the tile. */
  previewUrl: string;
  /** Set once the photo is up, so Try Again never sends it twice. */
  uploaded: { id: string; url: string } | null;
  refusal: ComposerRefusal | null;
}

/** How many of the first photos the server reads to suggest tags. */
export const SUGGEST_PHOTOS = 2;

export interface ComposerDetails {
  caption: string;
  /** Who the look is for; sent first in `style_tags`. */
  audience: PostAudience | null;
  /** Garment, occasion and fabric words, in the API's form ("aso-oke"). */
  styleTags: string[];
  /** Display units, as typed. */
  price: string;
  /** Hide the price and quote each request. */
  quote: boolean;
  /** Days, as typed. */
  turnaround: string;
  /** Garment length in cm, as typed; blank is none. */
  garmentLength: string;
  fabricNotes: string;
  altText: string;
}

export type PublishPhase = "idle" | "uploading" | "refused" | "failed";

/**
 * Where a photo sent up early (to be read for tags) stands: on its way, waiting
 * while the safety check starts after a quiet spell (up to four minutes), or
 * failed (Retry sends it again). A photo that is up, or refused by the gate (met
 * again, and shown, at Publish), has no entry.
 */
export type EarlyUpload =
  | { state: "sending" }
  | { state: "starting" }
  /** `message` is the sentence the page shows (uploadProblem). */
  | { state: "failed"; message: string };

/** What the API posts when no turnaround is sent (`turnaround_days`, 1 to 365). */
export const DEFAULT_TURNAROUND_DAYS = 14;
const MAX_TURNAROUND_DAYS = 365;
/** The garment length the API accepts, in cm. */
export const MIN_GARMENT_LENGTH_CM = 20;
export const MAX_GARMENT_LENGTH_CM = 300;

/** The garment length typed, in cm: null when blank, NaN when it is not a number in range. */
export function parseGarmentLength(typed: string): number | null {
  const text = typed.trim().replace(",", ".");
  if (text === "") return null;
  const cm = Number(text);
  return Number.isFinite(cm) &&
    cm >= MIN_GARMENT_LENGTH_CM &&
    cm <= MAX_GARMENT_LENGTH_CM
    ? Math.round(cm * 10) / 10
    : Number.NaN;
}

/** The longest the tag suggestion is waited for once the pictures are up. */
const SUGGEST_TIMEOUT_MS = 20_000;

export const MAX_PHOTOS = 10;
export const MAX_BYTES = 10 * 1024 * 1024;
const ALLOWED = ["image/jpeg", "image/png", "image/webp"];
export const CAPTION_MAX = 380;
export const FABRIC_MAX = 100;

const draftKey = composerDraftKey;

type SavedDraft = Omit<
  ComposerDetails,
  "altText" | "audience" | "garmentLength"
> & {
  garmentLength?: string;
  altText?: string;
  audience?: PostAudience | null;
};

/** A draft saved before the audience had its own picker kept "Women" and "Men" among its tags. */
function draftTags(saved: SavedDraft): {
  audience: PostAudience | null;
  styleTags: string[];
} {
  const tags = (saved.styleTags ?? []).map(normaliseTag).filter(Boolean);
  const audience =
    saved.audience ??
    tags.find((t): t is PostAudience => isAudience(t)) ??
    null;
  return {
    audience,
    styleTags: [...new Set(tags.filter((t) => !isAudience(t)))],
  };
}

function readDraft(username: string): SavedDraft | null {
  try {
    const raw = window.localStorage.getItem(draftKey(username));
    return raw ? (JSON.parse(raw) as SavedDraft) : null;
  } catch {
    return null;
  }
}

export function useComposer({
  username,
  designerName,
  currency,
  onPublished,
  onModelTagsFailed,
}: {
  username: string;
  designerName: string;
  /**
   * The designer's own currency (their profile country's); null when it is
   * not known, and then the look can only be quoted on request.
   */
  currency: string | null;
  onPublished?: (post: Post) => void;
  /** The look is up but its model tags did not save. */
  onModelTagsFailed?: () => void;
}) {
  const router = useRouter();
  // Wake the safety check while the poster picks photos; never waited for.
  useEffect(() => warmUploadGate(), []);
  const defaultAlt = tNow("Outfit by {designer}", { designer: designerName });
  const [photos, setPhotos] = useState<ComposerPhoto[]>([]);
  const [details, setDetails] = useState<ComposerDetails>({
    caption: "",
    audience: null,
    styleTags: [],
    price: "",
    quote: false,
    turnaround: "",
    garmentLength: "",
    fabricNotes: "",
    altText: defaultAlt,
  });
  const [modelTags, setModelTags] = useState<ModelSummary[]>([]);
  const [dropError, setDropError] = useState<string | null>(null);
  const [phase, setPhase] = useState<PublishPhase>("idle");
  const [fraction, setFraction] = useState(0);
  // The safety check is starting after a quiet spell; the photo goes again.
  const [safetyStarting, setSafetyStarting] = useState(false);
  const [refusedId, setRefusedId] = useState<string | null>(null);
  const [failure, setFailure] = useState<string | null>(null);
  const [earlyUploads, setEarlyUploads] = useState<Record<string, EarlyUpload>>(
    {},
  );
  const run = useRef(0);
  // What the poster chose themselves: a later suggestion never overrides it.
  const chosen = useRef({ audience: false, tags: false });
  // The tags the last suggestion added, so a new one replaces only those.
  const suggested = useRef<string[]>([]);
  const photosRef = useRef(photos);
  const captionRef = useRef(details.caption);
  // The pictures that went up early to be read for tags, by local id.
  const early = useRef(
    new Map<string, Promise<{ id: string; url: string } | null>>(),
  );
  const [vocabulary, setVocabulary] = useState<{
    key: string;
    words: TagVocabulary;
  } | null>(null);

  useEffect(() => {
    photosRef.current = photos;
    captionRef.current = details.caption;
  });

  // A saved draft comes back with the form; photos stay on the device only.
  useEffect(() => {
    const saved = readDraft(username);
    if (saved) {
      const kept = draftTags(saved);
      if (kept.audience) chosen.current.audience = true;
      if (kept.styleTags.length > 0) chosen.current.tags = true;
      setDetails((d) => ({
        ...d,
        ...saved,
        ...draftTags(saved),
        altText: saved.altText ?? d.altText,
      }));
    }
  }, [username]);

  // The default alt text follows the name once the account has loaded.
  useEffect(() => {
    setDetails((d) =>
      d.altText === "" || d.altText.startsWith("Outfit by ")
        ? { ...d, altText: defaultAlt }
        : d,
    );
  }, [defaultAlt]);

  const update = useCallback(
    (patch: Partial<ComposerDetails>) =>
      setDetails((d) => ({ ...d, ...patch })),
    [],
  );

  const addFiles = useCallback((files: File[]) => {
    setDropError(null);
    setPhotos((prev) => {
      const room = MAX_PHOTOS - prev.length;
      const accepted: ComposerPhoto[] = [];
      for (const file of files.slice(0, Math.max(room, 0))) {
        if (!ALLOWED.includes(file.type)) {
          setDropError("Images must be JPEG, PNG, or WebP");
          continue;
        }
        if (file.size > MAX_BYTES) {
          setDropError("Images must be 10 MB or smaller");
          continue;
        }
        accepted.push({
          localId: uuid(),
          file,
          previewUrl: URL.createObjectURL(file),
          uploaded: null,
          refusal: null,
        });
      }
      if (files.length > room) {
        setDropError(`Posts carry at most ${MAX_PHOTOS} images`);
      }
      return [...prev, ...accepted];
    });
  }, []);

  const setEarly = useCallback(
    (localId: string, next: EarlyUpload | null) =>
      setEarlyUploads((prev) => {
        if ((prev[localId]?.state ?? null) === (next?.state ?? null))
          return prev;
        const copy = { ...prev };
        if (next) copy[localId] = next;
        else delete copy[localId];
        return copy;
      }),
    [],
  );

  const removePhoto = useCallback(
    (localId: string) => {
      early.current.delete(localId);
      setEarly(localId, null);
      setPhotos((prev) => prev.filter((p) => p.localId !== localId));
    },
    [setEarly],
  );

  const movePhoto = useCallback((from: number, to: number) => {
    setPhotos((prev) => {
      if (from === to || from < 0 || to < 0) return prev;
      if (from >= prev.length || to >= prev.length) return prev;
      const next = [...prev];
      const [item] = next.splice(from, 1);
      next.splice(to, 0, item!);
      return next;
    });
  }, []);

  /** Adds the tag, or removes it when the poster already has it. */
  const toggleTag = useCallback((raw: string) => {
    const tag = normaliseTag(raw);
    if (!tag || isAudience(tag)) return;
    chosen.current.tags = true;
    setDetails((d) => ({
      ...d,
      styleTags: d.styleTags.includes(tag)
        ? d.styleTags.filter((t) => t !== tag)
        : [...d.styleTags, tag],
    }));
  }, []);

  const setAudience = useCallback((audience: PostAudience | null) => {
    chosen.current.audience = true;
    setDetails((d) => ({ ...d, audience }));
  }, []);

  /**
   * Sends one picture up now, once, so the server can read it for tags; Publish
   * reuses it. While it is on its way Publish waits, the safety check starting
   * says so, and a failure offers Retry (retryUpload) instead of failing quietly.
   */
  const uploadEarly = useCallback(
    (photo: ComposerPhoto) => {
      const known = early.current.get(photo.localId);
      if (known) return known;
      const current = () => early.current.get(photo.localId) === attempt;
      setEarly(photo.localId, { state: "sending" });
      const attempt: Promise<{ id: string; url: string } | null> =
        Promise.resolve()
          .then(() =>
            postsRepo.uploadMedia(photo.file, {
              onSafetyCheckStarting: () => {
                if (current()) setEarly(photo.localId, { state: "starting" });
              },
            }),
          )
          .then(
            (result) => {
              if (!current()) return result;
              setEarly(photo.localId, null);
              if (!result) return null;
              setPhotos((prev) =>
                prev.map((p) =>
                  p.localId === photo.localId
                    ? { ...p, uploaded: result, refusal: null }
                    : p,
                ),
              );
              return result;
            },
            (error: unknown) => {
              if (!current()) return null;
              const refused =
                error instanceof ApiError &&
                (GATE_REFUSALS as readonly string[]).includes(error.code);
              // A refused picture is met again, and shown, at Publish; any other failure is shown now and stays until Retry.
              setEarly(
                photo.localId,
                refused
                  ? null
                  : { state: "failed", message: uploadProblem(error) },
              );
              return null;
            },
          );
      early.current.set(photo.localId, attempt);
      return attempt;
    },
    [setEarly],
  );

  /** Sends a photo whose early upload failed again. */
  const retryUpload = useCallback(
    (localId: string) => {
      const photo = photosRef.current.find((p) => p.localId === localId);
      if (!photo || photo.uploaded) return;
      early.current.delete(localId);
      void uploadEarly(photo);
    },
    [uploadEarly],
  );

  // The tags the server reads from the first photos; any failure is no
  // suggestion, never an error, and Publish is never held for it.
  const suggestKey = photos
    .slice(0, SUGGEST_PHOTOS)
    .map((p) => p.localId)
    .join(",");
  useEffect(() => {
    if (!suggestKey) return;
    let cancelled = false;
    const first = photosRef.current.slice(0, SUGGEST_PHOTOS);
    void (async () => {
      const sent = await Promise.all(first.map(uploadEarly));
      const ids = sent.flatMap((r) => (r ? [r.id] : []));
      let answer: TagSuggestion | null = null;
      if (ids.length > 0) {
        const stop = new AbortController();
        const timer = setTimeout(() => stop.abort(), SUGGEST_TIMEOUT_MS);
        try {
          answer = await postsRepo.tagSuggestions(
            ids,
            captionRef.current,
            stop.signal,
          );
        } catch {
          answer = null;
        } finally {
          clearTimeout(timer);
        }
      }
      if (cancelled) return;
      if (answer) {
        const previous = suggested.current;
        const next = (answer.tags ?? [])
          .map(normaliseTag)
          .filter((t) => t && !isAudience(t));
        const audience = isAudience(String(answer.audience))
          ? answer.audience
          : null;
        setDetails((d) => ({
          ...d,
          audience: chosen.current.audience
            ? d.audience
            : (audience ?? d.audience),
          styleTags: chosen.current.tags
            ? d.styleTags
            : [
                ...new Set([
                  ...d.styleTags.filter((t) => !previous.includes(t)),
                  ...next,
                ]),
              ],
        }));
        if (!chosen.current.tags) suggested.current = next;
      }
      setVocabulary({
        key: suggestKey,
        words: answer?.vocabulary?.garment ? answer.vocabulary : TAG_VOCABULARY,
      });
    })();
    return () => {
      cancelled = true;
    };
  }, [suggestKey, uploadEarly]);
  const suggesting = suggestKey !== "" && vocabulary?.key !== suggestKey;

  // A blank turnaround posts the API's own default.
  const turnaroundDays =
    details.turnaround.trim() === ""
      ? DEFAULT_TURNAROUND_DAYS
      : Math.floor(Number(details.turnaround));
  const garmentLengthCm = parseGarmentLength(details.garmentLength);
  // Everything that keeps Publish off, in the words the page shows.
  const pendingUploads = photos.flatMap((p) => {
    const at = earlyUploads[p.localId]?.state;
    return at ? [at] : [];
  });
  const blockers = [
    ...(photos.length === 0 ? [N_("Add at least one photo.")] : []),
    ...(pendingUploads.some((at) => at !== "failed")
      ? [N_("Wait for your photos to upload.")]
      : []),
    ...(pendingUploads.includes("failed")
      ? [N_("A photo didn’t upload. Retry it to publish.")]
      : []),
    ...(details.caption.trim().length === 0 ? [N_("Write a caption.")] : []),
    ...(Number.isFinite(turnaroundDays) &&
    turnaroundDays >= 1 &&
    turnaroundDays <= MAX_TURNAROUND_DAYS
      ? []
      : [N_("Turnaround must be 1 to 365 days.")]),
    ...(Number.isNaN(garmentLengthCm)
      ? [N_("Garment length must be 20 to 300 cm.")]
      : []),
  ];
  const canPublish = blockers.length === 0 && phase !== "uploading";

  const saveDraft = useCallback(() => {
    try {
      window.localStorage.setItem(draftKey(username), JSON.stringify(details));
      return true;
    } catch {
      return false;
    }
  }, [username, details]);

  // Photos stay on this device only; a session that ends warns before they go.
  useEffect(() => {
    if (photos.length === 0) return;
    return registerUnsavedWork("composer", saveDraft);
  }, [photos.length, saveDraft]);

  const publish = useCallback(async () => {
    if (!canPublish) return null;
    const id = ++run.current;
    const live = () => id === run.current;
    setPhase("uploading");
    setFailure(null);
    setRefusedId(null);
    setFraction(0);
    const total = photos.reduce((sum, p) => sum + p.file.size, 0) || 1;
    let done = photos
      .filter((p) => p.uploaded)
      .reduce((sum, p) => sum + p.file.size, 0);
    setFraction(done / total);
    const uploaded = new Map(photos.map((p) => [p.localId, p.uploaded]));
    for (const photo of photos) {
      if (uploaded.get(photo.localId)) continue;
      const sentEarly = await early.current.get(photo.localId);
      if (!live()) return null;
      if (sentEarly) {
        uploaded.set(photo.localId, sentEarly);
        done += photo.file.size;
        setFraction(done / total);
        continue;
      }
      try {
        const result = await postsRepo
          .uploadMedia(photo.file, {
            onProgress: (share) => {
              if (live()) setFraction((done + share * photo.file.size) / total);
            },
            onSafetyCheckStarting: () => {
              if (live()) setSafetyStarting(true);
            },
          })
          .finally(() => {
            if (live()) setSafetyStarting(false);
          });
        uploaded.set(photo.localId, result);
        done += photo.file.size;
        if (live()) {
          setPhotos((prev) =>
            prev.map((p) =>
              p.localId === photo.localId
                ? { ...p, uploaded: result, refusal: null }
                : p,
            ),
          );
        }
      } catch (error) {
        if (!live()) return null;
        const refused =
          error instanceof ApiError &&
          (GATE_REFUSALS as readonly string[]).includes(error.code);
        if (refused) {
          const token = error.details?.appeal_token;
          setPhotos((prev) =>
            prev.map((p) =>
              p.localId === photo.localId
                ? {
                    ...p,
                    refusal: {
                      message: error.message,
                      appealToken: typeof token === "string" ? token : null,
                      review: "idle",
                    },
                  }
                : p,
            ),
          );
          setRefusedId(photo.localId);
          setPhase("refused");
        } else {
          setFailure(
            "Couldn’t publish your outfit. Your photos and details are saved, try again.",
          );
          setPhase("failed");
        }
        return null;
      }
    }
    if (!live()) return null;
    const alt = details.altText.trim() || defaultAlt;
    const notes = details.fabricNotes.trim();
    const priceMinor =
      details.quote || !currency ? null : inputToMinor(details.price, currency);
    try {
      const post = await postsRepo.create({
        caption: [details.caption.trim(), notes].filter(Boolean).join("\n"),
        style_tags: [
          ...new Set(
            [details.audience, ...details.styleTags.map(normaliseTag)].filter(
              (t): t is string => Boolean(t),
            ),
          ),
        ],
        base_price_cents: priceMinor,
        price:
          priceMinor === null
            ? null
            : { amount_minor: priceMinor, currency: currency! },
        turnaround_days: turnaroundDays,
        ...(garmentLengthCm !== null && !Number.isNaN(garmentLengthCm)
          ? { garment_length_cm: garmentLengthCm }
          : {}),
        media: photos.map((p) => ({
          url: uploaded.get(p.localId)!.url,
          media_id: uploaded.get(p.localId)!.id,
          alt_text: alt,
        })),
      });
      if (!live()) return null;
      if (modelTags.length > 0) {
        await modelTagsRepo
          .set(
            post.id,
            modelTags.map((m) => m.person.username),
          )
          .catch(() => onModelTagsFailed?.());
      }
      setPhase("idle");
      try {
        window.localStorage.removeItem(draftKey(username));
      } catch {
        // a blocked store has no draft to clear
      }
      onPublished?.(post);
      router.push(`/p/${post.id}`);
      return post;
    } catch (error) {
      if (!live()) return null;
      const known = uploadFailure(error);
      setFailure(
        known.kind !== "unknown"
          ? known.message
          : "Couldn’t publish your outfit. Your photos and details are saved, try again.",
      );
      setPhase("failed");
      return null;
    }
  }, [
    canPublish,
    photos,
    details,
    defaultAlt,
    turnaroundDays,
    garmentLengthCm,
    username,
    currency,
    modelTags,
    onPublished,
    onModelTagsFailed,
    router,
  ]);

  const cancelPublish = useCallback(() => {
    run.current += 1;
    setPhase("idle");
  }, []);

  const closeRefusal = useCallback(() => {
    setPhase("idle");
    setRefusedId(null);
  }, []);

  const askForReview = useCallback(
    async (localId: string) => {
      const token = photos.find((p) => p.localId === localId)?.refusal
        ?.appealToken;
      if (!token) return;
      const set = (review: ComposerRefusal["review"]) =>
        setPhotos((prev) =>
          prev.map((p) =>
            p.localId === localId && p.refusal
              ? { ...p, refusal: { ...p.refusal, review } }
              : p,
          ),
        );
      set("asking");
      try {
        await postsRepo.askForReview(token);
        set("sent");
      } catch {
        set("failed");
      }
    },
    [photos],
  );

  const refused = useMemo(
    () => photos.find((p) => p.localId === refusedId) ?? null,
    [photos, refusedId],
  );

  return {
    photos,
    /** The photos sent up early that are not up yet, by local id. */
    earlyUploads,
    retryUpload,
    details,
    update,
    modelTags,
    setModelTags,
    toggleTag,
    setAudience,
    /** The server's suggestion is on its way; the vocabulary is the one it answers with. */
    suggestion: {
      loading: suggesting,
      vocabulary:
        vocabulary?.key === suggestKey ? vocabulary.words : TAG_VOCABULARY,
    },
    addFiles,
    removePhoto,
    movePhoto,
    dropError,
    canPublish,
    blockers,
    phase,
    safetyStarting,
    fraction,
    failure,
    refused,
    publish,
    cancelPublish,
    closeRefusal,
    askForReview,
    saveDraft,
    defaultAlt,
  };
}
