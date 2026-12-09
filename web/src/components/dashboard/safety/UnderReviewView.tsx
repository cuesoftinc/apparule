"use client";

// Under Review (Figma Web 12, flows/trust-safety.md §1): the owner of a held
// post sees why it is hidden, where its review stands and what happens next.
// Loading, error and no-access (anyone but the owner) have their own frames.
import clsx from "clsx";
import { Bell, Eye, Flag, type LucideIcon } from "lucide-react";
import type { ReactNode } from "react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { useReviewStatus } from "@/controllers/use-moderation";
import { formatAgo } from "@/lib/format";
import type { ReviewStatus } from "@/models";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { DialogAction } from "../vault/DialogAction";
import { Bone } from "../settings/PaneParts";
import { BannerRow } from "./BannerRow";
import { StatePanel } from "./StatePanel";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";

const STAGES = ["Submitted", "In Review", "Decision", "Done"];
export const GUIDELINES_HREF = "https://cuesoft.gitbook.io/apparule";

const NEXT: { icon: LucideIcon; text: string }[] = [
  {
    icon: Eye,
    text: N_("A person checks your post against the Community Guidelines."),
  },
  { icon: Bell, text: N_("You get a notification as soon as we decide.") },
  { icon: Flag, text: N_("If we remove it, you can appeal once.") },
];

const postedLabel = (iso: string) => {
  const age = formatAgo(iso);
  return /^(now|\d+h)$/.test(age) ? tNow("today") : tNow("{age} ago", { age });
};

function Actions({
  onBack,
  loading = false,
}: {
  onBack: () => void;
  loading?: boolean;
}) {
  const t = useT();
  return (
    <div className="flex flex-col items-stretch gap-[18px] pt-12 md:flex-row md:items-center md:gap-4 md:pt-8">
      <DialogAction
        kind={loading ? "secondary" : "primary"}
        size="xl"
        disabled={loading}
        className="w-full md:w-auto md:min-w-[240px]"
        onClick={onBack}
      >
        {t("Back to Profile")}
      </DialogAction>
      <a
        href={GUIDELINES_HREF}
        target="_blank"
        rel="noreferrer"
        className="mx-auto inline-flex h-10 cursor-pointer items-center rounded-card px-3 text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none md:mx-0"
      >
        {t("Read Community Guidelines")}
      </a>
    </div>
  );
}

/** A text line's box at its line height, holding a bone of the given width. */
function LineBone({ line, bone }: { line: string; bone: string }) {
  return (
    <span className={clsx("flex items-center", line)}>
      <Bone className={clsx("h-3 rounded-pill", bone)} />
    </span>
  );
}

/**
 * Loading. Under 744 the phone's blocks, then the actions; from 744 the
 * loaded page's own frame (Status): the banner, the post row, the progress
 * bars and step line, and from 1024 What Happens Next in the second column
 * with the actions under it, each at its loaded place.
 */
function Skeleton({ children }: { children: ReactNode }) {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading")}
      className="flex flex-col pt-8 md:pt-0 lg:grid lg:grid-cols-2 lg:gap-x-12"
    >
      <div className="flex min-w-0 flex-col">
        <div className="flex flex-col md:hidden">
          <Bone className="h-[74px] w-[min(353px,100%)] rounded-card" />
          <div className="flex items-center gap-4 pt-4">
            <Bone className="size-14 shrink-0 rounded-pill" />
            <div className="flex flex-col gap-2">
              <Bone className="h-3 w-[200px] rounded-pill" />
              <Bone className="h-3 w-[140px] rounded-pill" />
            </div>
          </div>
          <div className="flex flex-col gap-3 pt-4">
            <Bone className="h-3 w-[min(353px,100%)] rounded-pill" />
            <Bone className="h-3 w-[min(303px,86%)] rounded-pill" />
            <Bone className="h-3 w-[min(263px,74%)] rounded-pill" />
          </div>
        </div>
        <div
          data-testid="review-skeleton-wide"
          className="hidden min-w-0 flex-col md:flex"
        >
          <div className="flex items-center gap-3 border-b border-border px-4 py-3">
            <Bone className="size-6 shrink-0 rounded-pill" />
            <div className="flex min-w-0 flex-1 flex-col gap-0.5">
              <LineBone line="h-5" bone="w-48 max-w-full" />
              <LineBone line="h-4" bone="w-64 max-w-full" />
            </div>
          </div>
          <div className="flex items-center gap-3 pt-4">
            <Bone className="size-20 shrink-0 rounded-card" />
            <div className="flex min-w-0 flex-col">
              <LineBone line="h-5" bone="w-40" />
              <LineBone line="h-4" bone="w-56 max-w-full" />
            </div>
          </div>
          <div className="flex gap-1.5 pt-4">
            {[0, 1, 2, 3].map((i) => (
              <span key={i} className="h-[3px] flex-1 rounded-pill bg-border" />
            ))}
          </div>
          <div className="pt-2.5">
            <LineBone line="h-[18px]" bone="w-36" />
          </div>
        </div>
      </div>
      <div className="flex min-w-0 flex-col">
        <div className="hidden flex-col md:flex">
          <div className="pt-5 lg:pt-0">
            <LineBone line="h-5 lg:h-[26px]" bone="w-36" />
          </div>
          <div className="flex flex-col gap-3 pt-3">
            {["w-72", "w-64", "w-56"].map((w) => (
              <div key={w} className="flex items-center gap-3">
                <Bone className="size-5 shrink-0 rounded-md" />
                <LineBone line="h-5" bone={`${w} max-w-full`} />
              </div>
            ))}
          </div>
        </div>
        {children}
      </div>
    </div>
  );
}

function Status({
  review,
  children,
}: {
  review: ReviewStatus;
  /** The actions, under What Happens Next. */
  children: ReactNode;
}) {
  const t = useT();
  const stage = STAGES[review.step - 1] ?? STAGES[1];
  return (
    <div className="flex flex-col lg:grid lg:grid-cols-2 lg:gap-x-12">
      <div className="flex min-w-0 flex-col">
        <BannerRow
          tone="warn"
          title={
            review.kind === "story"
              ? t("Your story is under review")
              : t("Your post is under review")
          }
          testId="review-banner"
          className="mt-8 md:mt-0"
        >
          {review.reason ||
            t("A person is taking a look at it. Usually within a day.")}
        </BannerRow>
        <div className="flex items-center gap-3 pt-4">
          <span className="relative size-14 shrink-0 overflow-hidden rounded-card bg-border/40 md:size-20">
            {review.thumb_url ? (
              <Image
                src={review.thumb_url}
                alt=""
                fill
                sizes="80px"
                className="object-cover"
              />
            ) : null}
          </span>
          <div className="flex min-w-0 flex-col">
            <p className="text-body font-semibold text-text">
              {review.caption}
            </p>
            <p className="text-micro text-text-2">
              {t("Posted")} {postedLabel(review.created_at)}{" "}
              {t("· Hidden until reviewed")}
            </p>
          </div>
        </div>
        <div
          aria-hidden
          className="flex gap-1.5 pt-4"
          data-testid="review-progress"
        >
          {Array.from({ length: review.steps }, (_, i) => (
            <span
              key={i}
              className={clsx(
                "h-[3px] flex-1 rounded-pill",
                i < review.step ? "bg-accent-start" : "bg-border",
              )}
            />
          ))}
        </div>
        <p className="pt-2.5 text-caption text-text-2">
          {t("Step")} {review.step} {t("of")} {review.steps} · {stage}
        </p>
      </div>
      <div className="flex min-w-0 flex-col">
        <h2 className="pt-5 text-body font-semibold text-text lg:pt-0 lg:font-display lg:text-title">
          {t("What Happens Next")}
        </h2>
        <ul className="flex flex-col gap-3 pt-3">
          {NEXT.map(({ icon: Icon, text }) => (
            <li key={text} className="flex items-center gap-3">
              <Icon
                size={20}
                strokeWidth={1.5}
                aria-hidden
                className="shrink-0 text-text"
              />
              <span className="text-body text-text-2">{text}</span>
            </li>
          ))}
        </ul>
        {children}
      </div>
    </div>
  );
}

/** Under 744 a state sits where the phone screen drew it, under the header. */
const PHONE_STATE = "max-md:items-stretch max-md:justify-start max-md:py-0";

export function UnderReviewView({ postId }: { postId: string }) {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  const { review, loading, error, forbidden, reload } = useReviewStatus(postId);
  const toProfile = () =>
    router.push(account ? `/dashboard/${account.username}` : "/dashboard");

  return (
    // Under 744 the phone column as before: 20 px sides (none from 640, at
    // most 640 wide), clear of the tab bar, the arrow at the column's edge.
    <AppPage className="max-md:mx-auto max-md:min-h-screen max-md:max-w-[640px] max-md:px-5 max-md:pb-28 min-[640px]:max-md:px-0">
      <div data-testid="under-review" className="contents">
        <div className="flex shrink-0 flex-col max-md:-mx-3">
          <PageHeader
            title={t("Under Review")}
            back={{ label: N_("Back to profile"), onBack: toProfile }}
          />
        </div>
        {loading ? (
          <PageBody>
            <Skeleton>
              <Actions onBack={toProfile} loading />
            </Skeleton>
          </PageBody>
        ) : forbidden ? (
          <PageState className={PHONE_STATE}>
            <StatePanel
              kind="denied"
              title={t("You can’t view this review")}
              body={t(
                "Only the person who posted it can see its review status.",
              )}
              actionLabel={t("Back to Profile")}
              actionKind="tonal"
              onAction={toProfile}
              className="max-md:pt-[210px]"
            />
          </PageState>
        ) : error || !review ? (
          <PageState className={PHONE_STATE}>
            <StatePanel
              kind="error"
              title={t("Couldn’t load this review")}
              body={t("Check your connection and try again.")}
              actionLabel={t("Try Again")}
              onAction={() => void reload()}
              className="max-md:pt-[205px]"
            />
          </PageState>
        ) : (
          <PageBody>
            <Status review={review}>
              <Actions onBack={toProfile} />
            </Status>
          </PageBody>
        )}
      </div>
    </AppPage>
  );
}
