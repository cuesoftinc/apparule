"use client";

// The Measure tab's portrait (R60): reads the latest picture at once, then
// asks for one through the shared picture controller when there is none.
import { useEffect, useMemo, useState } from "react";
import { portraitRepo } from "@/models/repositories/portrait-repo";
import type { TryOnRender } from "@/models";
import type { Picture } from "./try-on-photo-state";
import type { RenderOptions } from "./try-on-render";
import { useRenderedPhoto } from "./use-rendered-photo";

export function useMeasurePortrait(
  enabled: boolean,
  active: boolean,
  options: RenderOptions = {},
) {
  // undefined: still reading the latest picture.
  const [latest, setLatest] = useState<TryOnRender | null | undefined>(
    undefined,
  );
  useEffect(() => {
    if (!enabled) return;
    let live = true;
    portraitRepo.latest().then(
      (held) => live && setLatest(held),
      () => live && setLatest(null),
    );
    return () => {
      live = false;
    };
  }, [enabled]);

  const prior = useMemo<Picture | null>(
    () =>
      latest?.status === "ready" && latest.image_url
        ? { imageUrl: latest.image_url, personKind: latest.person_kind }
        : null,
    [latest],
  );
  return useRenderedPhoto({
    loaded: enabled && latest !== undefined,
    prior,
    key: "portrait",
    active,
    render: (signal) => portraitRepo.render(signal),
    remove: () => portraitRepo.remove(),
    failed: async () => (await portraitRepo.latest())?.status === "failed",
    priorFailed: latest?.status === "failed",
    options,
  });
}
