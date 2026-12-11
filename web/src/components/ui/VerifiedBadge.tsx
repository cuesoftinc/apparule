"use client";

// VerifiedBadge — the verified check disc (Figma master: accent-gradient disc,
// 2px bg keyline, white check). The Avatar wears it for a verified designer;
// RoleBadges wears it by a name for a press or buyer account staff verified
// (R122), each with its own label.
import clsx from "clsx";
import Link from "next/link";
import { Check } from "lucide-react";
import { useT } from "@/i18n/I18nProvider";

export function VerifiedDisc({
  label,
  className,
  iconSize,
  testId = "verified-badge",
}: {
  label: string;
  className?: string;
  iconSize: number;
  testId?: string;
}) {
  return (
    <span
      data-testid={testId}
      title={label}
      className={clsx(
        "grid place-items-center rounded-pill border-2 border-bg bg-accent-gradient text-on-accent",
        className,
      )}
    >
      <Check size={iconSize} strokeWidth={3} aria-label={label} />
    </span>
  );
}

export interface RoleBadgeFlags {
  username: string;
  press_verified?: boolean;
  buyer_verified?: boolean;
}

/** True when staff verified the account's press or buyer role. */
export const hasRoleBadge = (
  person: Pick<RoleBadgeFlags, "press_verified" | "buyer_verified">,
) => Boolean(person.press_verified || person.buyer_verified);

/**
 * The verified badges by a name: Verified Press (it opens the press profile)
 * and Verified Buyer. Nothing is drawn for an account with neither.
 */
export function RoleBadges({
  person,
  className,
}: {
  person: RoleBadgeFlags;
  className?: string;
}) {
  const t = useT();
  if (!hasRoleBadge(person)) return null;
  return (
    <span
      data-testid="role-badges"
      className={clsx("inline-flex shrink-0 items-center gap-1", className)}
    >
      {person.press_verified ? (
        <Link
          href={`/press/${encodeURIComponent(person.username)}`}
          aria-label={t("Verified Press")}
          className="inline-grid cursor-pointer rounded-pill transition-opacity duration-120 ease-standard hover:opacity-80 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start active:opacity-70 motion-reduce:transition-none"
        >
          <VerifiedDisc
            label={t("Verified Press")}
            iconSize={9}
            className="size-4"
            testId="press-badge"
          />
        </Link>
      ) : null}
      {person.buyer_verified ? (
        <VerifiedDisc
          label={t("Verified Buyer")}
          iconSize={9}
          className="size-4"
          testId="buyer-badge"
        />
      ) : null}
    </span>
  );
}
