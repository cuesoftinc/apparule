"use client";

// A session that ends while the dashboard is open (the API answers
// token_expired or unauthenticated): auth state is cleared and the shell
// sends the visitor to /signin?next=<this page>. Work a sign-out would lose
// (the composer's photos) is warned about first (flows/auth.md §2).
import { useCallback, useEffect, useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { SESSION_EXPIRED } from "@/lib/api";
import { rememberExpiredReturn } from "@/lib/session-expiry";
import { hasUnsavedWork, saveUnsavedWork } from "@/lib/unsaved-work";
import { useT } from "@/i18n/I18nProvider";

export function SessionExpiryGuard() {
  const t = useT();
  const { status, signOut } = useAuth();
  const [warning, setWarning] = useState(false);

  const endSession = useCallback(() => {
    saveUnsavedWork();
    setWarning(false);
    void signOut();
  }, [signOut]);

  useEffect(() => {
    if (status !== "signed_in") return;
    const onExpired = () => {
      rememberExpiredReturn(
        `${window.location.pathname}${window.location.search}`,
      );
      if (hasUnsavedWork()) setWarning(true);
      else endSession();
    };
    window.addEventListener(SESSION_EXPIRED, onExpired);
    return () => window.removeEventListener(SESSION_EXPIRED, onExpired);
  }, [status, endSession]);

  return (
    <Sheet
      open={warning}
      onOpenChange={(open) => {
        if (!open) endSession();
      }}
      title={t("Your Session Ended")}
      centered
      size="narrow"
    >
      <div className="flex flex-col gap-4">
        <p className="text-body text-text-2">
          {t(
            "The photos in your composer are not saved and will be lost. Your draft details stay on this device.",
          )}
        </p>
        <footer className="flex gap-2">
          <Button className="flex-1" onClick={endSession}>
            {t("Sign In")}
          </Button>
        </footer>
      </div>
    </Sheet>
  );
}
