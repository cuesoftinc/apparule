"use client";

import { useSearchParams } from "next/navigation";
import { Suspense } from "react";
import { ReelCard } from "@/components/reels/ReelCard";
import type { Reel } from "@/models/entities/reel";
import { landingAsset, publicAsset } from "@/lib/public-asset";

const BASE: Reel = {
  id: "reel-agbada-fitting",
  kind: "reel",
  designer: {
    id: "acc-reel-kola",
    username: "kola.studio",
    display_name: "Kola Studio",
    avatar_url: publicAsset("/reels/avatar-iyabo.asooke.jpg"),
    is_designer: true,
  },
  caption:
    "Kola Studio bespoke tailoring, cut to your measure and ready in two weeks.",
  price: { amount_minor: 8500, currency: "GBP" },
  duration_ms: 20_000,
  playback: {
    state: "ready",
    poster_url: publicAsset("/reels/marchetti-agbada-suit.jpg"),
  },
  like_count: 1800,
  comment_count: 24,
  repost_count: 41,
  view_count: 9000,
  share_count: 210,
  liked: false,
  saved: false,
  reposted: false,
  created_at: "2026-12-05T09:00:00Z",
};

const SPONSORED: Reel = {
  ...BASE,
  id: "reel-sponsored",
  designer: {
    ...BASE.designer,
    id: "acc-nneka",
    username: "nneka.obi",
    display_name: "Nneka Obi",
    avatar_url: publicAsset("/reels/avatar-chinedu.ok.jpg"),
  },
  playback: {
    state: "ready",
    poster_url: landingAsset("/landing/look-kaftan.w960.webp"),
  },
  sponsored: {
    serve_id: "serve-1",
    label: "Sponsored",
    advertiser: {
      id: "acc-nneka",
      username: "nneka.obi",
      display_name: "Nneka Obi",
      avatar_url: null,
    },
    expires_at: "2026-12-07T09:00:00Z",
  },
};

function Preview() {
  const state = useSearchParams().get("state") ?? "ready";
  return (
    <main className="mx-auto w-full max-w-[630px] bg-bg-elev">
      {state === "loading" ? (
        <ReelCard state="loading" />
      ) : state === "error" ? (
        <ReelCard state="error" reel={BASE} />
      ) : (
        <ReelCard reel={state === "sponsored" ? SPONSORED : BASE} />
      )}
    </main>
  );
}

export function ReelCardPreview() {
  return (
    <Suspense>
      <Preview />
    </Suspense>
  );
}
