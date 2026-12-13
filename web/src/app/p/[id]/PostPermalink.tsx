"use client";

// /p/{post_id} — public post permalink (pages.md B2 note), the MI-9 share
// target. Figma "Post Permalink": signed in it sits inside the rail shell with
// the Post bar; signed out it sits under the landing nav with the Sign In to
// Request block above the post. On a phone both are one column.
import { useState } from "react";
import { useRouter } from "next/navigation";
import type { Post } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import { PostOptionsSheet } from "@/components/dashboard/feed/PostOptionsSheet";
import { RequestStepperSheet } from "@/components/dashboard/feed/RequestStepperSheet";
import { DashboardShell } from "@/components/dashboard/DashboardShell";
import { PostDetailView } from "@/components/dashboard/post/PostDetailView";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { LandingNav } from "@/components/landing/LandingNav";
import {
  landingBody,
  landingDisplay,
} from "@/components/landing/landing-fonts";
import { GetTheAppBanner } from "@/components/ui/GetTheAppBanner";
import { Spinner } from "@/components/ui/Spinner";
import { useT } from "@/i18n/I18nProvider";

function PostBody({ postId, signedIn }: { postId: string; signedIn: boolean }) {
  const t = useT();
  const router = useRouter();
  const [requestPost, setRequestPost] = useState<Post | null>(null);
  const [optionsPost, setOptionsPost] = useState<Post | null>(null);
  const [optionsAnchor, setOptionsAnchor] = useState<HTMLElement | null>(null);
  return (
    <>
      <h1 className="sr-only">{t("Post")}</h1>
      <PostDetailView
        postId={postId}
        variant="page"
        signedOut={!signedIn}
        onSignInRequired={() => router.push("/signin")}
        onBack={() =>
          window.history.length > 1 ? router.back() : router.push("/dashboard")
        }
        onRequest={signedIn ? (post) => setRequestPost(post) : undefined}
        onOverflow={
          signedIn
            ? (post, anchor) => {
                setOptionsAnchor(anchor ?? null);
                setOptionsPost(post);
              }
            : undefined
        }
      />
      <RequestStepperSheet
        post={requestPost}
        onOpenChange={(open) => {
          if (!open) setRequestPost(null);
        }}
      />
      <PostOptionsSheet
        post={optionsPost}
        anchor={optionsAnchor}
        onOpenChange={(open) => {
          if (!open) setOptionsPost(null);
        }}
        // A blocked author's look reads as unavailable, so the page leaves.
        onBlocked={() => router.push("/dashboard")}
        // A deleted look has no page to stay on.
        onDeleted={() => router.push("/dashboard")}
      />
    </>
  );
}

export function PostPermalink({ postId }: { postId: string }) {
  const t = useT();
  const { status } = useAuth();

  if (status === "loading") {
    return (
      <main
        id="main"
        tabIndex={-1}
        aria-busy="true"
        className="flex min-h-screen items-center justify-center"
      >
        <Spinner size={28} kind="gradient" />
        <span className="sr-only">{t("Loading…")}</span>
      </main>
    );
  }

  if (status === "signed_in") {
    return (
      <DashboardShell>
        <PostBody postId={postId} signedIn />
      </DashboardShell>
    );
  }

  return (
    <ToastProvider>
      <PermalinkNav />
      <main id="main" tabIndex={-1} className="pt-6">
        <GetTheAppBanner />
        <PostBody postId={postId} signedIn={false} />
      </main>
    </ToastProvider>
  );
}

/** The landing nav, scoped to its own tokens, with anchors that lead home. */
function PermalinkNav() {
  return (
    <div
      className={`landing font-ln-body ${landingDisplay.variable} ${landingBody.variable}`}
    >
      <LandingNav homeHref="/" solid />
    </div>
  );
}
