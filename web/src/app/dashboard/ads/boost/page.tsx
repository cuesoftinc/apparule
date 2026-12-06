// AD6 · /dashboard/ads/boost?post={id}: the Boost dialog over the feed.
import type { Metadata } from "next";
import { Suspense } from "react";
import { BoostScreen } from "@/components/ads/BoostScreen";

export const metadata: Metadata = { title: "Boost Post — Apparule" };

export default function BoostPage() {
  return (
    <Suspense fallback={null}>
      <BoostScreen />
    </Suspense>
  );
}
