"use client";

// AD6 · Boost Sheet: promote one of your own looks with a budget and a
// number of days. A centred dialog over the page it was opened from.
import { RangeInput } from "@/components/ui/Input";
import { Picture } from "@/components/ui/Picture";
import { useRouter } from "next/navigation";
import { useEffect, useMemo, useState, type CSSProperties } from "react";
import { useAuth } from "@/auth/AuthContext";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import {
  classifyAdsError,
  useAdPromotable,
  type AdsLoad,
} from "@/controllers/use-ads";
import type { EstimateState } from "@/controllers/use-ad-draft";
import { ApiError } from "@/lib/api";
import { formatCount, formatMoney } from "@/lib/format";
import { browserRegion } from "@/lib/region";
import { adsRepo } from "@/models/repositories/ads-repo";
import type { Post } from "@/models/entities/post";
import type { AdAudience, AdRateCard } from "@/models/entities/ads";
import { AdsStateMessage } from "./AdsStateMessage";
import { Bone } from "@/components/ui/Skeleton";
import { Chip } from "@/components/ui/Chip";
import { EstimateCard } from "./EstimateCard";
import { currencyRowTitle, nameFromCaption } from "./ads-format";
import styles from "./ads.module.css";
import { useT } from "@/i18n/I18nProvider";

const DURATIONS = [3, 7, 14] as const;
const DAY = 86_400_000;
const HOUR = 3_600_000;
/** The slider tops out at four times the least a campaign can run on. */
const MAX_FACTOR = 4;

function startsAt(now: number): number {
  return Math.ceil((now + 2 * HOUR) / HOUR) * HOUR;
}

/** A boost reaches the account's own country, or everywhere when it has none. */
function boostAudience(country: string | null | undefined): AdAudience {
  const code = country?.trim().toUpperCase();
  return { kind: "everyone", regions: code ? [{ country: code }] : [] };
}

function BoostBody({ post, rate }: { post: Post; rate: AdRateCard }) {
  const t = useT();
  const router = useRouter();
  const country = useAuth().account?.profile_location?.country;
  const audience = useMemo(() => boostAudience(country), [country]);
  const feed = rate.placements.find((p) => p.placement === "feed");
  const min = feed?.min_budget_minor ?? rate.min_budget_minor ?? 0;
  const max = min * MAX_FACTOR;
  const step = Math.max(1, Math.round(min / 25));
  const [budget, setBudget] = useState(Math.round((min * 2.56) / step) * step);
  const [days, setDays] = useState<(typeof DURATIONS)[number]>(7);
  const [estimate, setEstimate] = useState<EstimateState>({ status: "idle" });
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);
  const [now] = useState(() => Date.now());

  const start = startsAt(now);
  const startIso = new Date(start).toISOString();
  const endIso = new Date(start + days * DAY).toISOString();

  useEffect(() => {
    let live = true;
    const timer = setTimeout(() => {
      adsRepo
        .estimate({
          placements: ["feed"],
          audience,
          budget_minor: budget,
          currency: rate.currency,
          starts_at: startIso,
          ends_at: endIso,
        })
        .then(
          (e) => {
            if (live) setEstimate({ status: "ready", estimate: e });
          },
          () => {
            if (live) setEstimate({ status: "error" });
          },
        );
    }, 200);
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [audience, budget, days, rate.currency, startIso, endIso]);

  const percent = max > min ? ((budget - min) / (max - min)) * 100 : 0;

  const boost = async () => {
    const media = post.media[0];
    setBusy(true);
    setFailure(null);
    try {
      const draft = await adsRepo.create({
        name: nameFromCaption(post.caption) || "Boosted post",
        creative: {
          kind: "promoted_post",
          post_id: post.id,
          media_url: media?.url,
        },
        placements: ["feed"],
        audience,
        currency: rate.currency,
        budget_minor: budget,
        starts_at: startIso,
        ends_at: endIso,
      });
      await adsRepo.submit(draft.id);
      router.push(`/dashboard/ads/${draft.id}/review`);
    } catch (error) {
      setFailure(
        error instanceof ApiError && error.code === "budget_too_low"
          ? "Budget is too low"
          : "Couldn’t boost this post",
      );
      setBusy(false);
    }
  };

  return (
    <div
      data-testid="boost-dialog"
      data-state="ready"
      className="flex flex-col gap-4"
    >
      <div className="flex items-center gap-3">
        <span className="relative block size-[54px] shrink-0 overflow-hidden rounded-card bg-raised">
          {post.media[0] ? (
            <Picture
              src={post.media[0].url}
              variants={post.media[0].variants}
              alt=""
              fill
              sizes="54px"
              className="object-cover"
            />
          ) : null}
        </span>
        <span className="flex min-w-0 flex-col">
          <span className="line-clamp-2 text-body font-semibold text-text">
            {post.caption}
          </span>
          <span className="tnum text-micro text-text-2">
            {formatCount(post.like_count)} {t("likes ·")} {post.comment_count}{" "}
            {t("comments")}
          </span>
        </span>
      </div>
      <div>
        <div className="flex items-baseline justify-between">
          <label
            htmlFor="boost-budget"
            className="text-caption font-semibold text-text"
          >
            {t("Total Budget")}
          </label>
          <output
            htmlFor="boost-budget"
            className="tnum text-body font-semibold text-text"
          >
            {formatMoney(budget, rate.currency)}
          </output>
        </div>
        <RangeInput
          id="boost-budget"
          aria-label={t("Total budget")}
          min={min}
          max={max}
          step={step}
          value={budget}
          onChange={(e) => setBudget(Number(e.target.value))}
          className={styles.slider}
          style={{ "--fill": `${percent}%` } as CSSProperties}
        />
        <div className="flex justify-between text-caption text-text-2">
          <span>
            {t("Min")} {formatMoney(min, rate.currency)}
          </span>
          <span>
            {t("Max")} {formatMoney(max, rate.currency)}
          </span>
        </div>
      </div>
      <div role="group" aria-label={t("Days to run")} className="flex gap-2">
        {DURATIONS.map((d) => (
          <Chip
            key={d}
            label={t("{d} Days", { d: d })}
            kind={days === d ? "selected" : "default"}
            onClick={() => setDays(d)}
          />
        ))}
      </div>
      <EstimateCard
        state={estimate}
        currency={rate.currency}
        budgetMinor={budget}
        cpmMinor={feed?.cpm_minor}
        onRetry={() => setEstimate({ status: "loading" })}
      />
      {failure ? (
        <p
          role="alert"
          className="text-center text-caption font-semibold text-error"
        >
          {failure}
        </p>
      ) : null}
      <Button loading={busy} onClick={() => void boost()}>
        {failure
          ? t("Try Again")
          : t("Boost for {amount}", {
              amount: formatMoney(budget, rate.currency),
            })}
      </Button>
    </div>
  );
}

/** No currency is known for this boost: the person picks the one to pay in. */
function BoostCurrencyChoice({
  currencies,
  onPick,
  onClose,
}: {
  currencies: string[];
  onPick: (currency: string) => void;
  onClose: () => void;
}) {
  const t = useT();
  if (currencies.length === 0) {
    return (
      <div data-testid="boost-dialog" data-state="error">
        <AdsStateMessage
          kind="error"
          title={t("Couldn’t load the price")}
          body={t("Ads can’t be paid for right now.")}
          actionLabel={t("Close")}
          onAction={onClose}
        />
      </div>
    );
  }
  return (
    <div
      data-testid="boost-dialog"
      data-state="currency"
      className="flex flex-col gap-4"
    >
      <p className="text-body font-semibold text-text">
        {t("Choose a currency")}
      </p>
      <div
        role="group"
        aria-label={t("Currency")}
        className="flex flex-wrap gap-2"
      >
        {currencies.map((code) => (
          <Chip
            key={code}
            label={currencyRowTitle(code)}
            kind={false ? "selected" : "default"}
            onClick={() => onPick(code)}
          />
        ))}
      </div>
    </div>
  );
}

function BoostSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading the price")}
      data-testid="boost-dialog"
      data-state="loading"
      className="flex flex-col gap-3"
    >
      <div className="flex items-center gap-3">
        <Bone className="size-[54px] shrink-0" />
        <Bone className="h-2.5 flex-1" />
      </div>
      <Bone className="h-10 w-full" />
      <Bone className="h-10 w-full" />
      <Bone className="h-16 w-full" />
      <div className="flex flex-col gap-2">
        <Bone className="h-2.5 w-14" />
        <Bone className="h-2.5 w-[50%]" />
        <Bone className="h-2.5 w-[64%]" />
        <Bone className="h-2.5 w-[38%]" />
      </div>
      <Bone className="h-12 w-full" />
    </div>
  );
}

export function BoostDialog({
  postId,
  onClose,
}: {
  /** The look to boost; the newest of your own when absent. */
  postId: string | null;
  onClose: () => void;
}) {
  const t = useT();
  const { account } = useAuth();
  const own = useAdPromotable(account?.username ?? "");
  const [rate, setRate] = useState<AdsLoad<AdRateCard>>({ status: "loading" });
  const [attempt, setAttempt] = useState(0);
  // The currency the person picked when the card named none of their own.
  const [picked, setPicked] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    // The account's own currency, else the viewer's region's: never assumed.
    (picked
      ? adsRepo.rateCard(picked)
      : adsRepo.rateCard(undefined, browserRegion())
    ).then(
      (data) => {
        if (live) setRate({ status: "ready", data });
      },
      (error: unknown) => {
        if (live) setRate(classifyAdsError(error));
      },
    );
    return () => {
      live = false;
    };
  }, [picked, attempt]);

  const retry = () => {
    setRate({ status: "loading" });
    own.reload();
    setAttempt((n) => n + 1);
  };

  const posts = own.state.status === "ready" ? own.state.data : [];
  const post = postId ? posts.find((p) => p.id === postId) : posts[0];

  let body;
  if (rate.status === "denied" || (own.state.status === "ready" && !post)) {
    body = (
      <div data-testid="boost-dialog" data-state="denied">
        <AdsStateMessage
          kind="denied"
          title={t("Boost is for your own posts")}
          body={t(
            "Switch to the designer account that made this post to boost it.",
          )}
          actionLabel={t("Close")}
          onAction={onClose}
        />
      </div>
    );
  } else if (rate.status === "error" || own.state.status === "error") {
    body = (
      <div data-testid="boost-dialog" data-state="error">
        <AdsStateMessage
          kind="error"
          title={t("Couldn’t load the price")}
          body={t("Check your connection and try again.")}
          actionLabel={t("Try Again")}
          onAction={retry}
        />
      </div>
    );
  } else if (rate.status === "ready" && post && rate.data.currency === "") {
    body = (
      <BoostCurrencyChoice
        currencies={rate.data.supported_currencies
          .filter((c) => c.available)
          .map((c) => c.currency)}
        onPick={(code) => {
          setRate({ status: "loading" });
          setPicked(code);
        }}
        onClose={onClose}
      />
    );
  } else if (rate.status === "ready" && post) {
    body = <BoostBody post={post} rate={rate.data} />;
  } else {
    body = <BoostSkeleton />;
  }

  return (
    <Sheet
      open
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
      title={t("Boost Post")}
      centered
    >
      {body}
    </Sheet>
  );
}
