"use client";

// A held post or story: the banner on your own profile that opens its review.
import Link from "next/link";
import type { UnderReviewItem } from "@/models";
import { NoticeRow } from "@/components/ui/NoticeRow";
import { useT } from "@/i18n/I18nProvider";

export function UnderReviewBanner({ items }: { items: UnderReviewItem[] }) {
  const t = useT();
  const first = items[0];
  if (!first) return null;
  return (
    <Link
      href={`/dashboard/review/${encodeURIComponent(first.id)}`}
      data-testid="profile-review-banner"
      className="mx-4 mt-3 block cursor-pointer rounded-card md:mx-0 transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none"
    >
      <NoticeRow
        bare
        icon="alert"
        tone="warn"
        title={
          first.kind === "story"
            ? t("Your story is under review")
            : t("Your post is under review")
        }
        line={
          <>
            {t("A person is taking a look at it. Usually within a day.")}{" "}
            <span className="font-semibold text-text">{t("See Details")}</span>
          </>
        }
      />
    </Link>
  );
}
