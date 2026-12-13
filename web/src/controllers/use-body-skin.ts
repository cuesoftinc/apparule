"use client";

// The wearer's skin colour for the Try On 3D body: the tone saved with their
// body look (GET /me/body), so the fitted body wears the skin they chose.
import { useEffect, useState } from "react";
import { SKIN_TONES } from "@/components/body-viewer/bodyLook";
import { vaultRepo } from "@/models/repositories/vault-repo";

export function skinColourOf(tone: string | undefined): string | null {
  return SKIN_TONES.find((s) => s.id === tone)?.colour ?? null;
}

/** `ready` is true once the look was read (or could not be); `skin` is null when there is none to apply. */
export function useBodySkin(): { ready: boolean; skin: string | null } {
  const [state, setState] = useState<{ ready: boolean; skin: string | null }>({
    ready: false,
    skin: null,
  });
  useEffect(() => {
    let live = true;
    vaultRepo
      .body()
      .then(
        (body) =>
          live &&
          setState({ ready: true, skin: skinColourOf(body.look.skin_tone) }),
      )
      .catch(() => live && setState({ ready: true, skin: null }));
    return () => {
      live = false;
    };
  }, []);
  return state;
}
