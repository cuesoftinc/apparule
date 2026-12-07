"use client";

// The age gate on the app: a signed-in account that has not answered the age
// step (age_band null from GET /me) goes to it before any dashboard page
// paints, as the phone app's first sign-in redirect does. An older account
// shape without the field passes.
import { useEffect, type ReactNode } from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { Spinner } from "@/components/ui/Spinner";

export function AgeGate({ children }: { children: ReactNode }) {
  const { status, account } = useAuth();
  const router = useRouter();
  const unanswered = status === "signed_in" && account?.age_band === null;

  useEffect(() => {
    if (unanswered) router.replace("/signin/age");
  }, [unanswered, router]);

  if (unanswered) {
    return (
      <div
        aria-busy="true"
        data-testid="age-gate"
        className="flex min-h-dvh flex-1 items-center justify-center"
      >
        <Spinner size={28} kind="gradient" />
        <span className="sr-only">Loading…</span>
      </div>
    );
  }
  return <>{children}</>;
}
