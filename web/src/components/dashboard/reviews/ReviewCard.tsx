"use client";

// ReviewCard — one review: who wrote it, the stars, the words, the photos and
// the designer's one reply; Reply for the designer, Report for anyone else.
import { Pressable } from "@/components/ui/Pressable";
import { Flag, MessageSquareReply } from "@/components/icons";
import type { Review } from "@/models";
import { Avatar } from "@/components/ui/Avatar";
import { formatAgoPhrase } from "@/lib/format";
import { Bone } from "@/components/ui/Skeleton";
import { Stars } from "./Stars";
import { useT } from "@/i18n/I18nProvider";

export interface ReviewCardProps {
  review: Review;
  designerName: string;
  onReply?: (review: Review) => void;
  onReport?: (review: Review) => void;
}

const link =
  "inline-flex min-h-9 cursor-pointer items-center gap-1.5 rounded-pill px-2 text-caption font-semibold text-text-2 transition-colors duration-120 ease-standard hover:bg-hover hover:text-text active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start motion-reduce:transition-none";

export function ReviewCard({
  review,
  designerName,
  onReply,
  onReport,
}: ReviewCardProps) {
  const t = useT();
  return (
    <article
      data-testid="review-card"
      className="flex flex-col gap-2 border-b border-border py-4 last:border-b-0"
    >
      <header className="flex items-center gap-3">
        <Avatar
          size={40}
          name={review.reviewer.username}
          src={review.reviewer.avatar_url}
        />
        <div className="flex min-w-0 flex-1 flex-col">
          <span className="truncate text-body font-semibold text-text">
            {review.mine ? t("You") : review.reviewer.username}
          </span>
          <span className="text-caption text-text-2">
            {formatAgoPhrase(review.created_at)}
          </span>
        </div>
        <Stars value={review.rating} />
      </header>
      <p className="whitespace-pre-line text-body text-text">{review.body}</p>
      {review.photos.length > 0 ? (
        <ul className="flex gap-2" aria-label={t("Review photos")}>
          {review.photos.map((photo) => (
            <li
              key={photo.id}
              className="size-20 overflow-hidden rounded-card bg-border/40 md:size-24"
            >
              {/* eslint-disable-next-line @next/next/no-img-element -- signed media URL */}
              <img
                src={photo.url}
                alt={t("Photo from the review")}
                width={96}
                height={96}
                loading="lazy"
                decoding="async"
                className="size-full object-cover"
              />
            </li>
          ))}
        </ul>
      ) : null}
      {review.reply ? (
        <div
          data-testid="review-reply"
          className="ms-4 flex flex-col gap-1 border-s-2 border-border ps-3"
        >
          <span className="text-caption font-semibold text-text">
            {t("Reply from {name}", { name: designerName })}
          </span>
          <p className="whitespace-pre-line text-body text-text-2">
            {review.reply.body}
          </p>
        </div>
      ) : null}
      {(review.can_reply && onReply) || (!review.mine && onReport) ? (
        <div className="-ms-2 flex gap-1">
          {review.can_reply && onReply ? (
            <Pressable
              type="button"
              className={link}
              onClick={() => onReply(review)}
            >
              <MessageSquareReply size={16} aria-hidden />

              {t("Reply")}
            </Pressable>
          ) : null}
          {!review.mine && onReport ? (
            <Pressable
              type="button"
              className={link}
              onClick={() => onReport(review)}
              aria-label={t("Report this review")}
            >
              <Flag size={16} aria-hidden />

              {t("Report")}
            </Pressable>
          ) : null}
        </div>
      ) : null}
    </article>
  );
}

/** A review at its loaded size: avatar row, three text lines, photo row. */
export function ReviewCardSkeleton() {
  return (
    <div
      aria-hidden
      className="flex flex-col gap-2 border-b border-border py-4 last:border-b-0"
    >
      <div className="flex items-center gap-3">
        <Bone className="size-10 shrink-0 rounded-pill" />
        <div className="flex flex-1 flex-col gap-1.5">
          <Bone className="h-3.5 w-28 rounded-pill" />
          <Bone className="h-3 w-16 rounded-pill" />
        </div>
        <Bone className="h-4 w-24 rounded-pill" />
      </div>
      <Bone className="h-3.5 w-full rounded-pill" />
      <Bone className="h-3.5 w-4/5 rounded-pill" />
      <div className="flex gap-2 pt-1">
        <Bone className="size-20 rounded-card md:size-24" />
        <Bone className="size-20 rounded-card md:size-24" />
      </div>
    </div>
  );
}
