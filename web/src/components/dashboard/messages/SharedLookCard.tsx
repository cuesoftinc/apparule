"use client";

// Shared look in a chat (Message Bubble · Shared Look): a 180 by 320 card
// with the designer on top and the look's name, price and Fits You at the
// foot, over the look's picture. It opens the look.
import clsx from "clsx";
import { Check } from "@/components/icons";
import Image from "next/image";
import Link from "next/link";
import { formatMoney } from "@/lib/format";
import { useSharedPost } from "@/controllers/use-shared-post";
import { Face } from "./parts";
import { useT } from "@/i18n/I18nProvider";

function lookTitle(caption: string): string {
  const first = caption.split(/\s[—-]\s|\.\s|\.$/)[0] ?? caption;
  return first.length > 40 ? `${first.slice(0, 39)}…` : first;
}

export function SharedLookCard({
  postId,
  side,
}: {
  postId: string;
  side: "sent" | "received";
}) {
  const t = useT();
  const { post, loading } = useSharedPost(postId);
  const box = clsx(
    "relative h-80 w-[180px] shrink-0 overflow-hidden rounded-2xl",
    side === "sent" ? "self-end" : "self-start",
  );
  if (loading) {
    return (
      <div
        aria-hidden="true"
        data-testid="shared-look-skeleton"
        className={clsx(box, "bg-border")}
      />
    );
  }
  if (!post) {
    return (
      <div
        data-testid="shared-look-gone"
        className={clsx(
          box,
          "grid h-20 place-items-center border border-border px-page text-center text-micro text-text-2",
        )}
      >
        {t("This look is no longer available")}
      </div>
    );
  }
  const media = post.media[0];
  return (
    <Link
      href={`/p/${post.id}`}
      aria-label={t("View look: {title}", { title: lookTitle(post.caption) })}
      data-testid="shared-look"
      className={clsx(
        box,
        "block bg-immersive-card transition-transform duration-120 ease-standard hover:brightness-95 active:scale-[0.98] motion-reduce:transition-none motion-reduce:active:scale-100",
      )}
    >
      {media ? (
        <Image
          src={media.url}
          alt={media.alt_text}
          fill
          sizes="180px"
          className="object-cover"
        />
      ) : null}
      <span
        aria-hidden="true"
        className="absolute inset-0 bg-gradient-to-b from-scrim/60 via-transparent to-scrim/70"
      />
      <span className="absolute start-2.5 top-2.5 flex items-center gap-2 text-micro font-semibold text-on-media">
        <Face
          src={post.designer.avatar_url ?? post.media[0]?.url}
          name={post.designer.display_name}
          size={24}
        />
        {post.designer.display_name}
      </span>
      <span className="absolute inset-x-3 bottom-3 flex flex-col gap-1">
        <span className="truncate text-body font-semibold text-on-media">
          {lookTitle(post.caption)}
        </span>
        <span className="flex items-center gap-2">
          <span className="tnum text-micro font-semibold text-on-media">
            {post.base_price_cents !== null
              ? formatMoney(post.base_price_cents, post.currency)
              : t("Quote on request")}
          </span>
          {post.fits_you ? (
            <span className="flex items-center gap-1 rounded-pill bg-fits-tint px-2.5 py-1 text-micro font-semibold text-fits">
              <Check size={12} aria-hidden />

              {t("Fits You")}
            </span>
          ) : null}
        </span>
      </span>
    </Link>
  );
}
