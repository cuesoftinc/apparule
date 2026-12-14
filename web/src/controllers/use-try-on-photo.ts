"use client";

// Photo tab controller of Try On (R59): the shared picture controller
// (use-rendered-photo.ts) asked for this post with the picked fabric and colour.
import { useMemo } from "react";
import type { TryOnLook } from "@/models";
import { tryOnRepo } from "@/models/repositories/try-on-repo";
import type { Picture } from "./try-on-photo-state";
import type { RenderOptions } from "./try-on-render";
import { PICK_SETTLE_MS, useRenderedPhoto } from "./use-rendered-photo";

export { PICK_SETTLE_MS };

export interface PhotoChoice {
  fabric_id: string | null;
  colour_id: string | null;
}

export function useTryOnPhoto(
  postId: string,
  look: TryOnLook | null,
  choice: PhotoChoice,
  active: boolean,
  options: RenderOptions = {},
) {
  const held = look?.render;
  const prior = useMemo<Picture | null>(
    () =>
      held?.status === "ready" && held.image_url
        ? { imageUrl: held.image_url, personKind: held.person_kind }
        : null,
    [held],
  );
  return useRenderedPhoto({
    // A picture is made of a ready garment only: asking before answers 404 garment_not_ready.
    loaded: look?.garment_3d?.status === "ready",
    prior,
    key: `${postId}|${choice.fabric_id ?? ""}|${choice.colour_id ?? ""}`,
    active,
    render: (signal) => tryOnRepo.render(postId, choice, signal),
    remove: () => tryOnRepo.deleteRender(postId),
    failed: async () =>
      (await tryOnRepo.look(postId)).render?.status === "failed",
    priorFailed: held?.status === "failed",
    options,
  });
}
