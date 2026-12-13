"use client";

// Profile photo controller: a chosen file opens the square crop, the cropped
// square goes up through the media ticket (kind "avatar"), then
// PATCH /me { avatar_media_id } saves it; removing sends null. Every phase
// the screen draws (cropping, uploading with progress, error with retry) is
// state here; the form beside it is never touched, so a failed upload keeps it.
import { useCallback, useEffect, useRef, useState } from "react";
import { ApiError } from "@/lib/api";
import { AVATAR_MAX_BYTES, AVATAR_TYPES } from "@/lib/avatar-crop";
import { N_, tNow } from "@/i18n/marker";
import { postsRepo } from "@/models/repositories/posts-repo";
import type { AccountPatch } from "@/models/repositories/account-repo";

type UploadStep = "sending" | "checking" | "starting" | "saving";

export type AvatarPhase =
  | { name: "idle" }
  | { name: "cropping"; src: string }
  | {
      name: "uploading";
      preview: string;
      progress: number;
      step: UploadStep;
    }
  | { name: "error"; preview: string; message: string }
  | { name: "removing" };

type Save = (patch: AccountPatch) => Promise<unknown>;

export const AVATAR_PICK_PROBLEM = N_(
  "Use a JPEG, PNG or WebP photo up to 10 MB.",
);

/** The line the screen shows for a refused or failed photo. */
export function avatarProblem(error: unknown): string {
  if (error instanceof ApiError) {
    if (error.code === "capability_unavailable")
      return tNow("Photo uploads aren’t available yet");
    if (
      error.status === 422 ||
      error.code === "validation_failed" ||
      error.code.startsWith("refused_")
    )
      return error.message;
  }
  return tNow("Couldn’t upload your photo. Try again.");
}

export function useAvatarUpload(save: Save) {
  const [phase, setPhase] = useState<AvatarPhase>({ name: "idle" });
  const [pickProblem, setPickProblem] = useState<string | null>(null);
  const urls = useRef(new Set<string>());
  const cropSrc = useRef<string | null>(null);
  const again = useRef<(() => void) | null>(null);

  const makeUrl = (blob: Blob) => {
    const url = URL.createObjectURL(blob);
    urls.current.add(url);
    return url;
  };
  const revokeAll = () => {
    for (const url of urls.current) URL.revokeObjectURL(url);
    urls.current.clear();
    cropSrc.current = null;
  };
  useEffect(() => revokeAll, []);

  const reset = useCallback(() => {
    revokeAll();
    again.current = null;
    setPhase({ name: "idle" });
  }, []);

  /** A chosen file: checked, then offered to the crop. */
  const pick = useCallback(
    (file: File | undefined) => {
      if (!file) return;
      if (!AVATAR_TYPES.includes(file.type) || file.size > AVATAR_MAX_BYTES) {
        setPickProblem(AVATAR_PICK_PROBLEM);
        return;
      }
      setPickProblem(null);
      reset();
      cropSrc.current = makeUrl(file);
      setPhase({ name: "cropping", src: cropSrc.current });
    },
    [reset],
  );

  const send = useCallback(
    (blob: Blob, preview: string) => {
      const attempt = async () => {
        const show = (step: UploadStep, progress = 0) =>
          setPhase({ name: "uploading", preview, progress, step });
        show("sending");
        try {
          const media = await postsRepo.uploadMedia(
            new File([blob], "avatar.jpg", { type: "image/jpeg" }),
            {
              kind: "avatar",
              onProgress: (fraction) => show("sending", fraction),
              onChecking: () => show("checking", 1),
              onSafetyCheckStarting: () => show("starting"),
            },
          );
          show("saving", 1);
          await save({ avatar_media_id: media.id });
          reset();
        } catch (error) {
          setPhase({ name: "error", preview, message: avatarProblem(error) });
        }
      };
      again.current = () => void attempt();
      void attempt();
    },
    [reset, save],
  );

  /** The cropped square: kept for a retry, then uploaded. */
  const upload = useCallback(
    (blob: Blob) => {
      if (cropSrc.current) {
        URL.revokeObjectURL(cropSrc.current);
        urls.current.delete(cropSrc.current);
        cropSrc.current = null;
      }
      send(blob, makeUrl(blob));
    },
    [send],
  );

  const remove = useCallback(() => {
    reset();
    const attempt = async () => {
      setPhase({ name: "removing" });
      try {
        await save({ avatar_media_id: null });
        reset();
      } catch (error) {
        setPhase({
          name: "error",
          preview: "",
          message:
            error instanceof ApiError && error.status === 422
              ? error.message
              : tNow("Couldn’t remove your photo. Try again."),
        });
      }
    };
    again.current = () => void attempt();
    void attempt();
  }, [reset, save]);

  return {
    phase,
    pickProblem,
    pick,
    upload,
    remove,
    retry: () => again.current?.(),
    cancel: reset,
  };
}
