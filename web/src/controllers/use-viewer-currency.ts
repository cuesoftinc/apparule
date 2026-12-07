"use client";

// The viewer's currency (C72), or null when none is known: the signed-in
// account's own country, then the browser's region. A surface drawn outside
// the session (a shared page, a preview) reads the browser's region alone.
import { useAuth } from "@/auth/AuthContext";
import { viewerCurrency } from "@/lib/viewer-currency";

function useAccountCountry(): string | null {
  try {
    return useAuth().account?.profile_location?.country ?? null;
  } catch {
    return null;
  }
}

export function useViewerCurrency(): string | null {
  return viewerCurrency(
    useAccountCountry(),
    typeof navigator === "undefined" ? undefined : navigator.language,
  );
}
