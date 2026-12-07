"use client";

// The Boost dialog over the feed it was opened from (Figma: Boost Sheet).
import { useRouter, useSearchParams } from "next/navigation";
import { FeedView } from "@/components/dashboard/feed/FeedView";
import { BoostDialog } from "./BoostDialog";

export function BoostScreen() {
  const router = useRouter();
  const post = useSearchParams().get("post");
  return (
    <>
      <FeedView />
      <BoostDialog postId={post} onClose={() => router.push("/dashboard")} />
    </>
  );
}
