"use client";

// The Measure tab's portrait (R60): reads the latest picture and the stored
// photo consent at once, then asks for one through the shared picture
// controller when there is none and the consent allows it (never asked shows
// the question, Not Now shows the 3D body alone). An
// account that never chose its body is asked Woman or Man first; the answer
// is saved as its body (Settings > Body) and the portrait asked for again.
import { useCallback, useEffect, useMemo, useState } from "react";
import { accountRepo } from "@/models/repositories/account-repo";
import type { BodyChoice } from "@/models/entities/account";
import { portraitRepo } from "@/models/repositories/portrait-repo";
import { tryOnRepo } from "@/models/repositories/try-on-repo";
import type { PhotoConsent, TryOnRender } from "@/models";
import type { Picture } from "./try-on-photo-state";
import type { RenderOptions } from "./try-on-render";
import { useRenderedPhoto } from "./use-rendered-photo";

export function useMeasurePortrait(
  enabled: boolean,
  active: boolean,
  options: RenderOptions = {},
) {
  // undefined: still reading the latest picture, and the stored consent.
  const [latest, setLatest] = useState<TryOnRender | null | undefined>(
    undefined,
  );
  const [consent, setConsent] = useState<PhotoConsent | null | undefined>(
    undefined,
  );
  useEffect(() => {
    if (!enabled) return;
    let live = true;
    portraitRepo.latest().then(
      (held) => live && setLatest(held),
      () => live && setLatest(null),
    );
    // A portrait is only ever made from the photo: without the consent it is not asked for (the server would answer 409).
    tryOnRepo.consent().then(
      (answer) => live && setConsent(answer),
      () => live && setConsent(null),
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
  const photo = useRenderedPhoto({
    loaded: enabled && latest !== undefined && consent !== undefined,
    prior,
    key: "portrait",
    active,
    render: (signal) => portraitRepo.render(signal),
    remove: () => portraitRepo.remove(),
    failed: async () => (await portraitRepo.latest())?.status === "failed",
    priorFailed: latest?.status === "failed",
    consent: consent ?? null,
    options,
  });
  const { retry } = photo;
  const chooseBody = useCallback(
    async (choice: BodyChoice) => {
      await accountRepo.updateMe({ body_choice: choice });
      retry();
    },
    [retry],
  );
  return { ...photo, chooseBody };
}
