"use client";

// The caller's own items held back for a person to check (the banner on the
// own profile opens the first). A failed read shows no banner.
import { useEffect, useState } from "react";
import type { UnderReviewItem } from "@/models";
import { moderationRepo } from "@/models/repositories/moderation-repo";

export function useUnderReview(enabled: boolean): UnderReviewItem[] {
  const [items, setItems] = useState<UnderReviewItem[]>([]);
  useEffect(() => {
    if (!enabled) return;
    let cancelled = false;
    moderationRepo.underReview().then(
      (page) => {
        if (!cancelled) setItems(page.items);
      },
      () => undefined,
    );
    return () => {
      cancelled = true;
    };
  }, [enabled]);
  return enabled ? items : [];
}
