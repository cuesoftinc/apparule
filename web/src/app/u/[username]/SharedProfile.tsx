"use client";

// /u/{username}, the shared profile link. Signed in it is the full profile
// inside the rail shell; signed out it sits under the landing nav with the
// Get the App banner, the profile anyone may read, and Sign In to Follow.
import { useAuth } from "@/auth/AuthContext";
import { DashboardShell } from "@/components/dashboard/DashboardShell";
import { ProfileView } from "@/components/dashboard/profile/ProfileView";
import { VisitorProfile } from "@/components/dashboard/profile/VisitorProfile";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { PermalinkNav } from "@/components/landing/PermalinkNav";
import { ProfileHeaderSkeleton } from "@/components/ui/ProfileHeader";
import { GetTheAppBanner } from "@/components/ui/GetTheAppBanner";
import { useT } from "@/i18n/I18nProvider";

export function SharedProfile({ username }: { username: string }) {
  const t = useT();
  const { status } = useAuth();

  if (status === "loading") {
    return (
      <main id="main" tabIndex={-1} aria-busy="true" className="min-h-screen">
        <ProfileHeaderSkeleton />
        <span className="sr-only">{t("Loading…")}</span>
      </main>
    );
  }

  if (status === "signed_in") {
    return (
      <DashboardShell>
        <ProfileView username={username} />
      </DashboardShell>
    );
  }

  return (
    <ToastProvider>
      <PermalinkNav />
      <main id="main" tabIndex={-1} className="pt-6">
        <GetTheAppBanner />
        <VisitorProfile username={username} />
      </main>
    </ToastProvider>
  );
}
