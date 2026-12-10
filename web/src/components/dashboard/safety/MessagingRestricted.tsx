"use client";

// Messaging Restricted (Figma Web 12): the warn Banner Row that replaces a
// chat's composer once staff restrict an account (data-model.md §2,
// ACCOUNT.messaging_restricted_until), with Ask for Review, and the dimmed
// composer that stays under it.
import { Camera } from "lucide-react";
import { formatDateUtc } from "@/lib/format";
import { DialogAction } from "../vault/DialogAction";
import { BannerRow } from "./BannerRow";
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
      <BannerRow tone="warn" title={t("Messaging is restricted")}>
        {t("You cannot send messages until")} {formatDateUtc(until)}{" "}
        {t("after reports from other members. You can still read your chats.")}
      </BannerRow>
      {onAskForReview ? (
        <DialogAction
          kind="secondary"
          size="xl"
          className="w-full"
          onClick={onAskForReview}
        >
          {t("Ask for Review")}
        </DialogAction>
      ) : null}
    </div>
  );
}

/** The composer while messaging is restricted: a pill that takes no input. */
export function RestrictedComposer() {
  const t = useT();
  return (
    <div
      aria-disabled="true"
      data-testid="restricted-composer"
      className="flex h-12 items-center gap-2 rounded-pill border border-border bg-bg-elev px-1.5"
    >
      <span className="grid size-9 place-items-center rounded-pill bg-accent-tint text-accent">
        <Camera size={20} strokeWidth={1.5} aria-hidden />
      </span>
      <span className="text-body text-text-2">
        {t("Messaging is restricted")}
      </span>
    </div>
  );
}
