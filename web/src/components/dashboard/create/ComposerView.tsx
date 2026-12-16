"use client";

// B5 — Post an Outfit (Figma "Post an Outfit", 1440 / 1024 / 390): the media
// on the left (the dropzone, then the grid), the details on the right (caption,
// style tags, base price or quote on request, turnaround, fabric notes, alt
// text), Save Draft and Publish. Publish opens the Publishing dialog; a
// refusal of the upload gate opens Not Accepted; a failure shows a banner and
// keeps the form. Non-designers see the Become a Designer upsell. Render-only
// over useComposer.
import { Chip } from "@/components/ui/Chip";
import clsx from "clsx";
import { useEffect, useRef, useState } from "react";
import { CircleAlert, User } from "@/components/icons";
import { useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { payoutsAvailable } from "@/models";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { Select } from "@/components/ui/Select";
import { Switch } from "@/components/ui/Switch";
import {
  ComposerMedia,
  type ComposerMediaHandle,
} from "@/components/create/ComposerMedia";
import {
  TagModelsDialog,
  TaggedModelsField,
} from "@/components/models/TagModelsDialog";
import { Sheet } from "@/components/ui/Sheet";
import { EmptyState } from "@/components/ui/EmptyState";
import { CREATOR_FORM_GRID } from "@/components/create/CreatorPage";
import { HangerIcon } from "@/components/icons/HangerIcon";
import { TextAreaField, TextField } from "@/components/ui/FormFields";
import { NotAcceptedBody, PostingRow } from "@/components/create/PostingParts";
import {
  CAPTION_MAX,
  DEFAULT_TURNAROUND_DAYS,
  FABRIC_MAX,
  useComposer,
  type ComposerPhoto,
  type EarlyUpload,
} from "@/controllers/use-composer";
import { SafetyStartingLine } from "@/components/ui/SafetyStartingLine";
import { useCountries } from "@/controllers/use-countries";
import { useProfileCountry } from "@/controllers/use-profile-country";
import { currencySymbol } from "@/lib/format";
import { tagLabel, vocabularyTags, type PostAudience } from "@/lib/post-tags";
import { countryOptions, currencyOfCountry } from "@/models/entities/reference";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { useToasts } from "../toast-context";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const AUDIENCES: { value: PostAudience; label: string }[] = [
  { value: "women", label: N_("Women") },
  { value: "men", label: N_("Men") },
  { value: "unisex", label: N_("Unisex") },
];

/**
 * The page title, from 744 (the phone keeps its bar), and for a designer the
 * posting rules under it; a person who cannot post is not shown them.
 */
function ComposerHeader({ rules = true }: { rules?: boolean }) {
  const t = useT();
  const router = useRouter();
  return (
    <>
      <PageHeader
        title={t("Post an Outfit")}
        back={{ onBack: () => router.back(), hideFrom: "md" }}
      />
      {rules ? (
        <p className="hidden text-body text-text-2 md:mt-1 md:block">
          {t(
            "Up to 10 photos, JPEG, PNG or WebP under 10 MB each. Videos are posted as Reels.",
          )}
        </p>
      ) : null}
    </>
  );
}

/**
 * Post an Outfit while the account loads: the page's own frame (headers,
 * the picture and the field column) with skeleton blocks. The shell draws it
 * too while the signed-in account is still being read.
 */
export function ComposerLoading() {
  return (
    <AppPage>
      <ComposerHeader />
      <PageBody className="px-page pt-2 md:px-0 md:pt-0">
        <div
          aria-busy="true"
          data-testid="composer-loading"
          className={clsx(CREATOR_FORM_GRID, "gap-y-8")}
        >
          <Skeleton
            kind="line"
            className="aspect-[408/350] h-auto! rounded-2xl!"
          />
          <div className="flex flex-col gap-4">
            {[0, 1, 2, 3, 4].map((i) => (
              <Skeleton key={i} kind="line" className="h-14! rounded-card!" />
            ))}
          </div>
        </div>
      </PageBody>
    </AppPage>
  );
}

/**
 * How the photos sent up early stand: the safety check starting after a quiet
 * spell (up to four minutes), or a photo that did not go up, with Retry. Publish
 * waits for both (the blockers say so).
 */
function EarlyUploadStatus({
  photos,
  earlyUploads,
  onRetry,
}: {
  photos: ComposerPhoto[];
  earlyUploads: Record<string, EarlyUpload>;
  onRetry: (localId: string) => void;
}) {
  const t = useT();
  const failed = photos.flatMap((p) => {
    const at = earlyUploads[p.localId];
    return at?.state === "failed" ? [{ localId: p.localId, ...at }] : [];
  });
  const starting = photos.some(
    (p) => earlyUploads[p.localId]?.state === "starting",
  );
  if (failed.length === 0 && !starting) return null;
  return (
    <div data-testid="early-upload-status" className="flex flex-col gap-2">
      {starting ? <SafetyStartingLine /> : null}
      {failed.length > 0 ? (
        <div
          role="alert"
          data-testid="early-upload-failed"
          className="flex items-center gap-3"
        >
          <CircleAlert size={20} className="shrink-0 text-error" aria-hidden />
          <p className="min-w-0 flex-1 text-caption text-text">
            {failed[0]!.message}
          </p>
          <Button
            kind="secondary"
            size="sm"
            data-testid="early-upload-retry"
            onClick={() => failed.forEach((p) => onRetry(p.localId))}
          >
            {t("Retry")}
          </Button>
        </div>
      ) : null}
    </div>
  );
}

export function ComposerView() {
  const t = useT();
  const { account, status } = useAuth();
  const router = useRouter();
  const { showToast } = useToasts();
  const countries = useCountries();
  const ownCountry = account?.profile_location?.country;
  // A look is priced in its designer's own currency, never an assumed one.
  const currency = currencyOfCountry(countries, ownCountry);
  const composer = useComposer({
    username: account?.username ?? "",
    designerName: account?.display_name ?? "designer",
    currency,
    onPublished: () =>
      showToast({ kind: "success", message: N_("Outfit published") }),
    onModelTagsFailed: () =>
      showToast({ kind: "error", message: N_("Couldn't tag the models") }),
  });
  const [tagging, setTagging] = useState(false);
  const profileCountry = useProfileCountry();
  const { details, update, suggestion } = composer;
  // The words the poster can still add: the server's vocabulary, less what they have.
  const addable = vocabularyTags(suggestion.vocabulary).filter(
    (tag) => !details.styleTags.includes(tag),
  );
  const media = useRef<ComposerMediaHandle>(null);
  // No country on the profile, so no currency: it is picked here, not in Settings.
  const needsCountry = !currency && !(ownCountry && countries === null);
  const paid = payoutsAvailable(account);
  // A look on an account never paid takes no requests, so none is quoted.
  useEffect(() => {
    if (!paid && details.quote) update({ quote: false });
  }, [paid, details.quote, update]);

  if (status === "loading" || !account) {
    return <ComposerLoading />;
  }

  // Creator-profile upsell for non-designers (pages.md B5).
  if (!account.designer.enabled) {
    return (
      <AppPage>
        <ComposerHeader rules={false} />
        <PageState>
          <EmptyState
            context="notice"
            role="status"
            icon={HangerIcon}
            title={t("Become a designer")}
            line={t(
              "Post outfits, take requests made to measure and get paid in Apparule.",
            )}
            ctaLabel={t("Become a Designer")}
            ctaHref="/dashboard/designer/onboarding"
            ctaTestId="become-designer"
            className="py-0"
          />
        </PageState>
      </AppPage>
    );
  }

  const kycPending = !account.designer.kyc_complete && paid;
  const first = composer.photos[0];
  const uploading = composer.phase === "uploading";
  const refused = composer.refused;
  const count = composer.photos.length;

  return (
    <AppPage>
      <ComposerHeader />
      <PageBody className="gap-4 px-page pb-6 max-md:pt-1 md:px-0 md:pb-0">
        {kycPending ? (
          <Banner
            tone="warn"
            actionLabel={t("Finish Verification")}
            onAction={() => router.push("/dashboard/designer/onboarding")}
          >
            {t(
              "You can publish now, but posts won't accept requests until your payout account is verified.",
            )}
          </Banner>
        ) : !paid ? (
          <Banner tone="info">
            {t(
              "Payouts aren't available on this account, so its looks don't take requests.",
            )}
          </Banner>
        ) : null}

        {composer.phase === "failed" && composer.failure ? (
          <div
            role="alert"
            data-testid="composer-error"
            className="-mt-4 flex h-[72px] items-center gap-3 border-b border-border"
          >
            <CircleAlert
              size={22}
              className="shrink-0 text-error"
              aria-hidden
            />
            <p className="text-body font-semibold text-text">
              {composer.failure}
            </p>
          </div>
        ) : null}

        <form
          className={clsx(CREATOR_FORM_GRID, "gap-y-8")}
          onSubmit={(event) => {
            event.preventDefault();
            void composer.publish();
          }}
        >
          <div className="flex min-w-0 flex-col gap-3">
            <ComposerMedia
              ref={media}
              photos={composer.photos}
              dropError={composer.dropError}
              onFiles={composer.addFiles}
              onRemove={composer.removePhoto}
              onMove={composer.movePhoto}
              disabled={uploading}
            />
            <EarlyUploadStatus
              photos={composer.photos}
              earlyUploads={composer.earlyUploads}
              onRetry={composer.retryUpload}
            />
          </div>

          <div className="flex min-w-0 flex-col gap-3">
            <TextAreaField
              label={t("Caption")}
              value={details.caption}
              maxLength={CAPTION_MAX}
              onChange={(event) => update({ caption: event.target.value })}
              helper={
                details.caption === ""
                  ? t("Tell customers about the outfit.")
                  : undefined
              }
              aria-required
            />

            <div className="flex flex-col gap-3">
              <h2
                id="style-tags-title"
                data-field-label=""
                className="text-body font-semibold text-text"
              >
                {t("Style Tags")}
              </h2>
              {count > 0 ? (
                <p className="text-micro text-text-2">
                  {t(
                    "Suggested from your photos. Change any of it before you publish.",
                  )}
                </p>
              ) : null}
              <ul
                className="flex flex-wrap gap-2"
                aria-label={t("Audience")}
                data-testid="audience-chips"
              >
                {AUDIENCES.map(({ value, label }) => (
                  <li
                    key={value}
                    className="flex h-11 items-center pointer-fine:h-8"
                  >
                    <Chip
                      label={t(label)}
                      kind={details.audience === value ? "selected" : "default"}
                      onClick={() =>
                        composer.setAudience(
                          details.audience === value ? null : value,
                        )
                      }
                    />
                  </li>
                ))}
              </ul>
              {details.styleTags.length > 0 || suggestion.loading ? (
                <ul
                  className="flex min-h-11 flex-wrap items-center gap-2 pointer-fine:min-h-8"
                  aria-labelledby="style-tags-title"
                  aria-busy={suggestion.loading}
                  data-testid="chosen-tags"
                >
                  {details.styleTags.map((tag) => (
                    <li
                      key={tag}
                      className="flex h-11 items-center pointer-fine:h-8"
                    >
                      <Chip
                        label={tagLabel(tag)}
                        kind="removable"
                        onClick={() => composer.toggleTag(tag)}
                        onRemove={() => composer.toggleTag(tag)}
                      />
                    </li>
                  ))}
                  {suggestion.loading ? (
                    <li
                      data-testid="tags-loading"
                      className="flex h-11 items-center gap-2 pointer-fine:h-8"
                    >
                      {["w-14", "w-[72px]"].map((width) => (
                        <SkeletonBlock
                          key={width}
                          className={clsx("h-8 rounded-pill", width)}
                        />
                      ))}
                      <span className="text-micro text-text-2">
                        {t("Reading your photos…")}
                      </span>
                    </li>
                  ) : null}
                </ul>
              ) : null}
              {addable.length > 0 ? (
                <>
                  <h3
                    data-field-label=""
                    className="text-body font-semibold text-text"
                  >
                    {t("Add Tags")}
                  </h3>
                  <ul
                    className="flex flex-wrap gap-2"
                    aria-label={t("Add Tags")}
                    data-testid="vocabulary-tags"
                  >
                    {addable.map((tag) => (
                      <li
                        key={tag}
                        className="flex h-11 items-center pointer-fine:h-8"
                      >
                        <Chip
                          label={tagLabel(tag)}
                          onClick={() => composer.toggleTag(tag)}
                        />
                      </li>
                    ))}
                  </ul>
                </>
              ) : null}
            </div>

            <TextField
              label={t("Base Price")}
              prefix={currency ? currencySymbol(currency) : undefined}
              inputMode="decimal"
              placeholder="0"
              value={details.quote || !currency ? "" : details.price}
              disabled={details.quote || !currency}
              onChange={(event) => update({ price: event.target.value })}
              helper={
                !needsCountry ? (
                  paid ? (
                    t("Customers see this as the starting price.")
                  ) : (
                    t("Customers see this price on the look.")
                  )
                ) : (
                  <span data-testid="price-needs-country">
                    {t(
                      "Pick your country to price a look in your own currency.",
                    )}
                    {paid
                      ? ` ${t("Until then, each request is quoted.")}`
                      : null}
                  </span>
                )
              }
            />
            {needsCountry ? (
              <div className="flex flex-col gap-1">
                <Select
                  searchable
                  aria-label={t("Country")}
                  options={countryOptions(countries, ownCountry)}
                  value={ownCountry || undefined}
                  placeholder={t("Select your country")}
                  disabled={profileCountry.saving || countries === null}
                  onValueChange={(country) => void profileCountry.save(country)}
                />
                {profileCountry.failed ? (
                  <p role="alert" className="text-caption text-error">
                    {t("Couldn't save your country. Try again.")}
                  </p>
                ) : null}
              </div>
            ) : null}

            {paid ? (
              <div
                data-toggle-row=""
                className="flex h-14 items-center gap-3.5"
              >
                <User size={24} className="shrink-0 text-text" aria-hidden />
                <div className="flex min-w-0 flex-1 flex-col">
                  <span id="quote-title" className="text-body text-text">
                    {t("Quote on Request")}
                  </span>
                  <span className="text-micro text-text-2">
                    {t("Hide the price and quote each request")}
                  </span>
                </div>
                <Switch
                  aria-label={t("Quote on Request")}
                  checked={details.quote}
                  onCheckedChange={(quote) => update({ quote })}
                  className="cursor-pointer"
                />
              </div>
            ) : null}

            <TaggedModelsField
              value={composer.modelTags}
              onChange={composer.setModelTags}
              onOpen={() => setTagging(true)}
            />

            <TextField
              label={t("Turnaround")}
              suffix="days"
              inputMode="numeric"
              placeholder={String(DEFAULT_TURNAROUND_DAYS)}
              helper={t("Left blank, a look is made in 14 days.")}
              value={details.turnaround}
              onChange={(event) =>
                update({ turnaround: event.target.value.replace(/\D/g, "") })
              }
              maxLength={3}
            />
            <TextField
              label={t("Garment length (cm)")}
              suffix="cm"
              inputMode="decimal"
              placeholder="140"
              helper={t(
                "Optional. From the highest point to the hem. It sets the 3D garment's length when a photo cuts off the hem.",
              )}
              value={details.garmentLength}
              onChange={(event) =>
                update({
                  garmentLength: event.target.value.replace(/[^\d.,]/g, ""),
                })
              }
              maxLength={5}
            />
            <TextField
              label={t("Fabric Notes")}
              value={details.fabricNotes}
              maxLength={FABRIC_MAX}
              onChange={(event) => update({ fabricNotes: event.target.value })}
            />
            <TextField
              label={t("Alt Text")}
              value={details.altText}
              onChange={(event) => update({ altText: event.target.value })}
              helper={t(
                "Describes the photos for people using screen readers.",
              )}
            />

            {composer.blockers.length > 0 ? (
              <ul
                id="publish-blockers"
                data-testid="publish-blockers"
                className="flex flex-col gap-1 pt-1 text-caption text-text-2"
              >
                {composer.blockers.map((reason) => (
                  <li key={reason}>{t(reason)}</li>
                ))}
              </ul>
            ) : null}
            <div className="flex gap-3 pb-6 pt-2">
              <Button
                kind="secondary"
                size="sm"
                className="flex-1"
                onClick={() => {
                  if (composer.saveDraft()) {
                    showToast({ kind: "success", message: N_("Draft saved") });
                  } else {
                    showToast({
                      kind: "error",
                      message: N_("Couldn’t save the draft"),
                    });
                  }
                }}
              >
                {t("Save Draft")}
              </Button>
              <Button
                type="submit"
                size="sm"
                className="flex-1"
                disabled={!composer.canPublish || uploading}
                aria-describedby={
                  composer.blockers.length > 0 ? "publish-blockers" : undefined
                }
                data-testid="composer-publish"
              >
                {t("Publish")}
              </Button>
            </div>
          </div>
        </form>
      </PageBody>

      <TagModelsDialog
        open={tagging}
        onOpenChange={setTagging}
        value={composer.modelTags}
        onDone={composer.setModelTags}
      />

      <Sheet
        centered
        bare
        open={uploading}
        onOpenChange={(open) => {
          if (!open) composer.cancelPublish();
        }}
        title={t("Publishing")}
        size="narrow"
        testId="publish-dialog"
        busy
      >
        <PostingRow
          thumb={first?.previewUrl ?? null}
          title={
            count === 1
              ? t("Uploading 1 photo")
              : t("Uploading {count} photos", { count })
          }
          phase={composer.safetyStarting ? "starting" : "uploading"}
          fraction={composer.fraction}
          cancelLabel={t("Cancel Upload")}
          onCancel={composer.cancelPublish}
          onTryAgain={() => void composer.publish()}
        />
      </Sheet>

      <Sheet
        centered
        bare
        open={composer.phase === "refused" && refused !== null}
        onOpenChange={(open) => {
          if (!open) composer.closeRefusal();
        }}
        title={t("Not Accepted")}
        size="narrow"
        testId="not-accepted-dialog"
      >
        {refused?.refusal ? (
          <NotAcceptedBody
            thumb={refused.previewUrl}
            subject="post"
            media="photo"
            message={refused.refusal.message}
            canAppeal={refused.refusal.appealToken !== null}
            review={refused.refusal.review}
            replaceLabel={t("Replace Photo")}
            onReview={() => void composer.askForReview(refused.localId)}
            onReplace={() => {
              composer.removePhoto(refused.localId);
              composer.closeRefusal();
              media.current?.open();
            }}
            onTryAgain={() => void composer.publish()}
          />
        ) : null}
      </Sheet>
    </AppPage>
  );
}
