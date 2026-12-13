"use client";

// Messaging Restricted (Figma Web 12): the warn Banner Row that replaces a
// chat's composer once staff restrict an account (data-model.md §2,
// ACCOUNT.messaging_restricted_until), with Ask for Review; the locked
// Composer stays under it.
import { formatDateUtc } from "@/lib/format";
import { Button } from "@/components/ui/Button";
import { NoticeRow } from "@/components/ui/NoticeRow";
import { useT } from "@/i18n/I18nProvider";

/** True while the restriction has not run out. */
export function isMessagingRestricted(
  until: string | null | undefined,
  now: Date = new Date(),
): until is string {
  return Boolean(until) && new Date(until as string).getTime() > now.getTime();
}

export function MessagingRestrictedBanner({
  until,
  onAskForReview,
}: {
  until: string;
  /** Present only where an appeal can be sent; without it the button is absent. */
  onAskForReview?: () => void;
}) {
  const t = useT();
  return (
    <div data-testid="messaging-restricted" className="flex flex-col gap-3">
      <NoticeRow
        bare
        icon="alert"
        tone="warn"
        title={t("Messaging is restricted")}
        line={
          <>
            {t("You cannot send messages until")} {formatDateUtc(until)}{" "}
            {t(
              "after reports from other members. You can still read your chats.",
            )}
          </>
        }
      />
      {onAskForReview ? (
        <Button kind="secondary" className="w-full" onClick={onAskForReview}>
          {t("Ask for Review")}
        </Button>
      ) : null}
    </div>
  );
}
