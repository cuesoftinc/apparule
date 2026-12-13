"use client";

// AD7 · Creative: the look or story to promote, its headline and button.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import Image from "next/image";
import { useRouter, useSearchParams } from "next/navigation";
import { useEffect, useMemo, useRef } from "react";
import { useAuth } from "@/auth/AuthContext";
import { Select } from "@/components/ui/Select";
import { useAdPromotable } from "@/controllers/use-ads";
import {
  STYLE_TAGS,
  draftFromCampaign,
  useAdDraft,
} from "@/controllers/use-ad-draft";
import { adsRepo } from "@/models/repositories/ads-repo";
import type { Post } from "@/models/entities/post";
import type { AdCta } from "@/models/entities/ads";
import { AdsContinue } from "./AdsContinue";
import { FormRow } from "@/components/ui/FormRow";
import { TextField } from "@/components/ui/FormFields";
import { AdsStateMessage } from "./AdsStateMessage";
import { AdsStepFrame } from "./AdsStepFrame";
import { Chip } from "@/components/ui/Chip";
import { CTA_LABELS } from "./ads-format";
import { stepHref } from "./StepRail";
import { useT } from "@/i18n/I18nProvider";

export const HEADLINE_MAX = 40;

const CTA_OPTIONS = (Object.keys(CTA_LABELS) as AdCta[]).map((value) => ({
  value,
  label: CTA_LABELS[value],
}));

/** The first sentence of a caption, cut to the headline limit. */
export function headlineFrom(caption: string): string {
  const first = caption.split(/(?<=[.!?])\s/)[0] ?? caption;
  const clean = first.replace(/[.!?]+$/, "").trim();
  if (clean.length <= HEADLINE_MAX) return clean;
  const cut = clean.slice(0, HEADLINE_MAX);
  const space = cut.lastIndexOf(" ");
  return (space > 12 ? cut.slice(0, space) : cut).trim();
}

export function CreativeStep() {
  const t = useT();
  const router = useRouter();
  const params = useSearchParams();
  const editId = params.get("edit");
  const copyId = params.get("copy") ?? editId;
  const { account } = useAuth();
  const { draft, update, replace } = useAdDraft();
  const { state, reload } = useAdPromotable(account?.username ?? "");
  const copied = useRef<string | null>(null);

  // Copy to New Campaign: prefill the draft from the ended campaign, once.
  useEffect(() => {
    if (!copyId || copied.current === copyId) return;
    copied.current = copyId;
    adsRepo.campaign(copyId).then(
      (campaign) =>
        replace({
          ...draftFromCampaign(campaign, draft),
          campaignId: editId ? campaign.id : null,
        }),
      () => undefined,
    );
    // The draft is read once, at the moment the copy lands.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [copyId, editId, replace]);

  const posts: Post[] = useMemo(
    () => (state.status === "ready" ? state.data : []),
    [state],
  );

  const choose = (post: Post) => {
    // A headline the designer typed is theirs; only one made from the last pick is replaced.
    const typed =
      draft.headline.trim() !== "" &&
      draft.headline !== headlineFrom(draft.postTitle ?? "");
    update({
      postId: post.id,
      mediaId: post.media[0]?.id ?? null,
      mediaUrl: post.media[0]?.url ?? null,
      postTitle: post.caption,
      ...(typed ? {} : { headline: headlineFrom(post.caption) }),
      styleTags: post.style_tags.filter((t) => STYLE_TAGS.includes(t)),
    });
  };

  const empty = state.status === "ready" && posts.length === 0;
  const ready =
    Boolean(draft.postId || draft.mediaId) && draft.headline.trim() !== "";

  return (
    <AdsStepFrame
      loading={state.status === "loading"}
      error={state.status === "error"}
      onRetry={reload}
    >
      {empty ? (
        <AdsStateMessage
          kind="no-post"
          title={t("Nothing to promote yet")}
          body={t(
            "Post a look or a story first, then come back to promote it.",
          )}
          actionLabel={t("Create a Post")}
          actionHref="/dashboard/create"
        />
      ) : (
        <div data-testid="creative-step">
          <h2 className="mt-9 text-title font-bold text-text">
            {t("Choose What to Promote")}
          </h2>
          <p className="text-body text-text-2">
            {t("People see it labelled Sponsored.")}
          </p>
          <div
            role="group"
            aria-label={t("Kind of ad")}
            className="mt-4 flex gap-2"
          >
            <Chip
              label={t("Feed Post")}
              kind={draft.creativeKind === "feed" ? "selected" : "default"}
              onClick={() => update({ creativeKind: "feed" })}
            />
            <Chip
              label={t("Story")}
              kind={draft.creativeKind === "story" ? "selected" : "default"}
              onClick={() => update({ creativeKind: "story" })}
            />
          </div>
          <div
            role="radiogroup"
            aria-label={
              draft.creativeKind === "story"
                ? t("Picture for the story ad")
                : t("Look to promote")
            }
            className="mt-4 grid max-w-[352px] grid-cols-3 gap-2"
          >
            {posts.map((post) => {
              const selected = draft.postId === post.id;
              const media = post.media[0];
              return (
                <Pressable
                  key={post.id}
                  type="button"
                  role="radio"
                  aria-checked={selected}
                  aria-label={post.caption}
                  onClick={() => choose(post)}
                  className={clsx(
                    "relative aspect-[4/5] w-full cursor-pointer overflow-hidden rounded-md bg-raised",
                    "outline-offset-2 transition-shadow duration-120 ease-standard motion-reduce:transition-none",
                    selected
                      ? "ring-2 ring-accent"
                      : "hover:ring-2 hover:ring-line-strong active:ring-accent",
                  )}
                >
                  {media ? (
                    <Image
                      src={media.url}
                      alt=""
                      fill
                      sizes="(max-width: 743px) 30vw, 200px"
                      className="object-cover"
                    />
                  ) : null}
                </Pressable>
              );
            })}
          </div>
          <TextField
            className="mt-4"
            label={t("Headline")}
            value={draft.headline}
            maxLength={HEADLINE_MAX}
            onChange={(e) => update({ headline: e.target.value })}
            helper={
              <span className="tnum">
                {draft.headline.length} {t("of")} {HEADLINE_MAX}{" "}
                {t("characters")}
              </span>
            }
          />
          <FormRow label={t("Button")} className="mt-2">
            <Select
              aria-label={t("Button")}
              options={CTA_OPTIONS}
              value={draft.cta}
              onValueChange={(v) => update({ cta: v as AdCta })}
            />
          </FormRow>
          <AdsContinue
            disabled={!ready}
            hint={
              draft.postId || draft.mediaId
                ? t("Add a headline to continue.")
                : t("Choose a look to continue.")
            }
            onClick={() => router.push(stepHref("audience"))}
          />
        </div>
      )}
    </AdsStepFrame>
  );
}
