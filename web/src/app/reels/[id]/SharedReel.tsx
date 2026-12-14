"use client";

// The body of /reels/{id}: a signed-in viewer moves on to the Reels player
// with this Reel first; a visitor reads the public permalink, which plays it.
import { useEffect } from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { PostSkeleton } from "@/components/dashboard/post/PostDetailView";
import { useT } from "@/i18n/I18nProvider";
import { reelHref } from "@/lib/reel-links";
import { PostPermalink } from "../../p/[id]/PostPermalink";

export function SharedReel({ reelId }: { reelId: string }) {
  const t = useT();
  const router = useRouter();
  const { status } = useAuth();

  useEffect(() => {
    if (status === "signed_in") router.replace(reelHref(reelId));
  }, [status, reelId, router]);

  if (status === "signed_out") return <PostPermalink postId={reelId} />;
  return (
    <main id="main" tabIndex={-1} aria-busy="true" className="min-h-screen">
      <PostSkeleton variant="page" signedOut />
      <span className="sr-only">{t("Loading…")}</span>
    </main>
  );
}
