"use client";

// Composer controller (B5): up to 10 photos kept on the device until Publish,
// drag-reorder, the details form, Save Draft, and a publish that uploads the
// photos with one progress, stops at the first refusal of the upload gate, and
// lands the post at the top of the feed.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api";
import { inputToMinor } from "@/lib/format";
import { GATE_REFUSALS, postsRepo } from "@/models/repositories/posts-repo";
import { modelTagsRepo } from "@/models/repositories/models-repo";
import type { ModelSummary } from "@/models/entities/modelling";
import type { Post } from "@/models";
import { uuid } from "@/lib/uuid";
import { composerDraftKey } from "@/lib/composer-draft";
import { registerUnsavedWork } from "@/lib/unsaved-work";
import { tNow } from "@/i18n/marker";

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

/** Style tags of the composer (Figma "Tags"). */
export const STYLE_TAGS = [
  "Women",
  "Men",
  "Ankara",
  "Adire",
  "Aso Oke",
  "Occasion",
] as const;

export interface ComposerDetails {
  caption: string;
  styleTags: string[];
  /** Display units, as typed. */
  price: string;
  /** Hide the price and quote each request. */
  quote: boolean;
  /** Days, as typed. */
  turnaround: string;
  fabricNotes: string;
  altText: string;
}

export type PublishPhase = "idle" | "uploading" | "refused" | "failed";

export const MAX_PHOTOS = 10;
export const MAX_BYTES = 10 * 1024 * 1024;
const ALLOWED = ["image/jpeg", "image/png", "image/webp"];
export const CAPTION_MAX = 380;
export const FABRIC_MAX = 100;

const draftKey = composerDraftKey;

type SavedDraft = Omit<ComposerDetails, "altText"> & { altText?: string };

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
  const defaultAlt = tNow("Outfit by {designer}", { designer: designerName });
  const [photos, setPhotos] = useState<ComposerPhoto[]>([]);
  const [details, setDetails] = useState<ComposerDetails>({
    caption: "",
    styleTags: [],
    price: "",
    quote: false,
    turnaround: "",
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
  const run = useRef(0);

  // A saved draft comes back with the form; photos stay on the device only.
  useEffect(() => {
    const saved = readDraft(username);
    if (saved) {
      setDetails((d) => ({
        ...d,
        ...saved,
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

  const removePhoto = useCallback((localId: string) => {
    setPhotos((prev) => prev.filter((p) => p.localId !== localId));
  }, []);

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

  const toggleTag = useCallback((tag: string) => {
    setDetails((d) => ({
      ...d,
      styleTags: d.styleTags.includes(tag)
        ? d.styleTags.filter((t) => t !== tag)
        : [...d.styleTags, tag],
    }));
  }, []);

  const turnaroundDays = Math.floor(Number(details.turnaround));
  const canPublish =
    photos.length > 0 &&
    details.caption.trim().length > 0 &&
    Number.isFinite(turnaroundDays) &&
    turnaroundDays > 0 &&
    phase !== "uploading";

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
        style_tags: details.styleTags.map((t) => t.toLowerCase()),
        base_price_cents: priceMinor,
        price:
          priceMinor === null
            ? null
            : { amount_minor: priceMinor, currency: currency! },
        turnaround_days: turnaroundDays,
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
      router.push("/dashboard");
      return post;
    } catch (error) {
      if (!live()) return null;
      setFailure(
        error instanceof ApiError && error.status === 422
          ? error.message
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
    details,
    update,
    modelTags,
    setModelTags,
    toggleTag,
    addFiles,
    removePhoto,
    movePhoto,
    dropError,
    canPublish,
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
