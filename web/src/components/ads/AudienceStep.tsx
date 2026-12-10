"use client";

// AD8 · Audience: who sees the ad. Everyone, followers or people with an
// interest in the picked styles, in one country and an age range.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Bell } from "lucide-react";
import { useRouter } from "next/navigation";
import { Select } from "@/components/ui/Select";
import {
  AGE_RANGES,
  STYLE_TAGS,
  useAdDraft,
  useAdEstimate,
} from "@/controllers/use-ad-draft";
import { useCountries } from "@/controllers/use-countries";
import { countryOptions } from "@/models/entities/reference";
import type { AdAudienceKind } from "@/models/entities/ads";
import { AdsContinue } from "./AdsContinue";
import { FieldShell } from "./AdsFields";
import { AdsStepFrame } from "./AdsStepFrame";
import { Bone } from "./AdsSkeleton";
import { ChoiceChip } from "./ChoiceChip";
import { formatReach } from "./ads-format";
import { stepHref } from "./StepRail";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

/** The Location option that names no country: the ad runs everywhere. */
const EVERYWHERE = "everywhere";

const KINDS: { kind: AdAudienceKind; title: string; body: string }[] = [
  {
    kind: "everyone",
    title: N_("Everyone"),
    body: N_("Anyone who uses Apparule in your area."),
  },
  {
    kind: "followers",
    title: N_("Followers"),
    body: N_("People who already follow you."),
  },
  {
    kind: "interests",
    title: N_("Interests"),
    body: N_("People who like what you make, like Ankara or Aso Oke."),
  },
];

export function AudienceStep() {
  const t = useT();
  const router = useRouter();
  const { draft, update } = useAdDraft();
  const countries = useCountries();
  const { state, retry } = useAdEstimate(draft, { needBudget: false });
  const interests = draft.audienceKind === "interests";
  const valid = !interests || draft.styleTags.length > 0;

  const toggleTag = (tag: string) =>
    update({
      styleTags: draft.styleTags.includes(tag)
        ? draft.styleTags.filter((t) => t !== tag)
        : [...draft.styleTags, tag],
    });

  const size =
    state.status === "ready" ? (state.estimate.audience_size ?? null) : null;

  return (
    <AdsStepFrame error={state.status === "error"} onRetry={retry}>
      <div data-testid="audience-step">
        <h2 className="mt-9 text-title font-bold text-text">
          {t("Who Should See It")}
        </h2>
        <p className="text-body text-text-2">
          {t("Choose the people most likely to love your work.")}
        </p>
        <div
          role="radiogroup"
          aria-label={t("Audience")}
          className="mt-2 flex flex-col"
        >
          {KINDS.map((k) => {
            const selected = draft.audienceKind === k.kind;
            return (
              <Pressable
                key={k.kind}
                type="button"
                role="radio"
                aria-checked={selected}
                onClick={() => update({ audienceKind: k.kind })}
                className="flex min-h-[70px] cursor-pointer items-center gap-3 border-b border-border text-start transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
              >
                <span
                  aria-hidden
                  className={clsx(
                    "grid size-[22px] shrink-0 place-items-center rounded-pill border-2",
                    selected ? "border-accent" : "border-line-strong",
                  )}
                >
                  {selected ? (
                    <span className="size-2.5 rounded-pill bg-accent" />
                  ) : null}
                </span>
                <span className="flex flex-col">
                  <span className="text-body font-semibold text-text">
                    {k.title}
                  </span>
                  <span className="text-caption text-text-2">{k.body}</span>
                </span>
              </Pressable>
            );
          })}
        </div>
        {interests ? (
          <div
            role="group"
            aria-label={t("Styles")}
            className="mt-3 flex flex-wrap gap-2"
          >
            {STYLE_TAGS.map((tag) => (
              <ChoiceChip
                key={tag}
                label={tag}
                selected={draft.styleTags.includes(tag)}
                onClick={() => toggleTag(tag)}
              />
            ))}
          </div>
        ) : null}
        {interests && draft.styleTags.length === 0 ? (
          <p role="alert" className="mt-2 text-caption text-error">
            {t("Pick at least one style")}
          </p>
        ) : null}
        <div className="mt-3 grid grid-cols-2 gap-x-1">
          <FieldShell label={t("Location")}>
            <Select
              variant="line"
              aria-label={t("Location")}
              options={[
                { value: EVERYWHERE, label: N_("Everywhere") },
                ...countryOptions(countries, draft.country),
              ]}
              value={draft.country || EVERYWHERE}
              onValueChange={(v) =>
                update({ country: v === EVERYWHERE ? "" : v })
              }
            />
          </FieldShell>
          <FieldShell label={t("Age Range")}>
            <Select
              variant="line"
              aria-label={t("Age Range")}
              options={AGE_RANGES.map((a) => ({
                value: a.value,
                label: a.label,
              }))}
              value={draft.ageRange}
              onValueChange={(v) => update({ ageRange: v })}
            />
          </FieldShell>
        </div>
        <div
          className="mt-3 flex items-center gap-3 border-b border-border px-3 pb-3"
          data-testid="audience-size"
        >
          <Bell size={22} className="text-accent" aria-hidden />
          {/* An estimate refused for the budget (not chosen until the next
              step) still has an audience: no size yet, never a skeleton
              that does not end. */}
          {state.status === "ready" || state.status === "too_low" ? (
            <div className="flex flex-col">
              <p className="text-body font-semibold text-text">
                {size === null
                  ? t("Your audience is ready")
                  : size < 1000
                    ? t("Under 1,000 people can see this")
                    : t("About {reach} people can see this", {
                        reach: formatReach(size),
                      })}
              </p>
              <p className="text-caption text-text-2">
                {t(
                  "Narrow your audience to reach people most likely to order.",
                )}
              </p>
            </div>
          ) : (
            <div
              role="status"
              aria-busy="true"
              aria-label={t("Estimating the audience")}
              className="flex flex-col gap-2"
            >
              <Bone className="h-3 w-48" />
              <Bone className="h-2.5 w-72" />
            </div>
          )}
        </div>
        <AdsContinue
          disabled={!valid}
          onClick={() => router.push(stepHref("budget"))}
        />
      </div>
    </AdsStepFrame>
  );
}
