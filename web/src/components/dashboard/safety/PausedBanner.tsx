"use client";

// A designer whose posts are paused (three escrow-timeout strikes in 90 days):
// the banner on their own profile and orders, until staff clear the pause.
import { useAuth } from "@/auth/AuthContext";
import { NoticeRow } from "@/components/ui/NoticeRow";
import { useT } from "@/i18n/I18nProvider";

export function PausedBanner({ className }: { className?: string }) {
  const t = useT();
  const { account } = useAuth();
  if (!account?.designer?.paused_at) return null;
  return (
    <NoticeRow
      bare
      icon="alert"
      tone="warn"
      testId="paused-banner"
      title={t("Your posts are paused")}
      className={className}
      line={t(
        "Three orders were refunded for not starting within 90 days, so new requests are on hold. Support will review your profile.",
      )}
    />
  );
}
