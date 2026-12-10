"use client";

// B5 — Post an Outfit (Figma "Post an Outfit", 1440 / 1024 / 390): the media
// on the left (the dropzone, then the grid), the details on the right (caption,
// style tags, base price or quote on request, turnaround, fabric notes, alt
// text), Save Draft and Publish. Publish opens the Publishing dialog; a
// refusal of the upload gate opens Not Accepted; a failure shows a banner and
// keeps the form. Non-designers see the Become a Designer upsell. Render-only
// over useComposer.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { useEffect, useRef, useState } from "react";
import { CircleAlert, User } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { payoutsAvailable } from "@/models";
import { AppBar } from "@/components/ui/AppBar";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { Skeleton } from "@/components/ui/Skeleton";
import { Switch } from "@/components/ui/Switch";
import {
  ComposerMedia,
  type ComposerMediaHandle,
} from "@/components/create/ComposerMedia";
import {
  TagModelsDialog,
  TaggedModelsField,
} from "@/components/models/TagModelsDialog";
import { CreatorDialog } from "@/components/create/CreatorDialog";
import { CreatorState } from "@/components/create/CreatorState";
import { CREATOR_FORM_GRID } from "@/components/create/CreatorPage";
import { Hanger } from "@/components/create/icons";
import { LineArea, LineInput } from "@/components/create/fields";
import { NotAcceptedBody, PostingRow } from "@/components/create/PostingParts";
import {
  CAPTION_MAX,
  FABRIC_MAX,
  STYLE_TAGS,
  useComposer,
} from "@/controllers/use-composer";
import { useCountries } from "@/controllers/use-countries";
import { currencySymbol } from "@/lib/format";
import { currencyOfCountry } from "@/models/entities/reference";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { useToasts } from "../toast-context";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

/**
 * The page title, from 744 (the phone keeps its bar), and for a designer the
 * posting rules under it; a person who cannot post is not shown them.
 */
function ComposerHeader({ rules = true }: { rules?: boolean }) {
  const t = useT();
  return (
    <>
      <PageHeader title={t("Post an Outfit")} hideOnPhone />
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

function PhoneHeader() {
  const t = useT();
  const router = useRouter();
  return (
    <AppBar
      kind="sub"
      title={t("Post an Outfit")}
      onBack={() => router.back()}
      className="h-11! md:hidden"
    />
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
      <PhoneHeader />
      <ComposerHeader />
      <PageBody className="px-4 pt-2 md:px-0 md:pt-0">
        <div
          aria-busy="true"
          data-testid="composer-loading"
          className={clsx(CREATOR_FORM_GRID, "gap-y-8")}
        >
          <Skeleton
            kind="line"
            className="aspect-[408/350] h-auto! rounded-[16px]!"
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
  const { details, update } = composer;
  const media = useRef<ComposerMediaHandle>(null);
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
        <PhoneHeader />
        <ComposerHeader rules={false} />
        <PageState>
          <CreatorState
            kind="locked"
            icon={Hanger}
            state="designer-upsell"
            title={t("Become a designer")}
            body={t(
              "Post outfits, take requests made to measure and get paid in Apparule.",
            )}
            actionLabel={t("Become a Designer")}
            actionHref="/dashboard/designer/onboarding"
            actionTestId="become-designer"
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
      <PhoneHeader />
      <ComposerHeader />
      <PageBody className="gap-4 px-4 pb-6 max-md:pt-1 md:px-0 md:pb-0">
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
          <ComposerMedia
            ref={media}
            photos={composer.photos}
            dropError={composer.dropError}
            onFiles={composer.addFiles}
            onRemove={composer.removePhoto}
            onMove={composer.movePhoto}
            disabled={uploading}
          />

          <div className="flex min-w-0 flex-col gap-3">
            <LineArea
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

            <div className="flex flex-col gap-1.5">
              <h2
                id="style-tags-title"
                data-field-label=""
                className="text-micro font-semibold text-text"
              >
                {t("Style Tags")}
              </h2>
              <ul
                className="flex flex-wrap gap-2"
                aria-labelledby="style-tags-title"
              >
                {STYLE_TAGS.map((tag) => {
                  const selected = details.styleTags.includes(tag);
                  return (
                    <li
                      key={tag}
                      className="flex h-11 items-center pointer-fine:h-8"
                    >
                      <Pressable
                        type="button"
                        aria-pressed={selected}
                        onClick={() => composer.toggleTag(tag)}
                        className={clsx(
                          "inline-flex h-8 cursor-pointer items-center whitespace-nowrap rounded-pill border px-3 text-micro font-semibold",
                          "transition-[color,background-color,border-color,transform] duration-120 ease-standard motion-reduce:transition-none",
                          selected
                            ? "border-transparent bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100"
                            : "border-border bg-bg text-text hover:bg-hover active:bg-pressed",
                        )}
                      >
                        {tag}
                      </Pressable>
                    </li>
                  );
                })}
              </ul>
            </div>

            <LineInput
              label={t("Base Price")}
              prefix={currency ? currencySymbol(currency) : undefined}
              inputMode="decimal"
              placeholder="0"
              value={details.quote || !currency ? "" : details.price}
              disabled={details.quote || !currency}
              onChange={(event) => update({ price: event.target.value })}
              helper={
                currency || (ownCountry && countries === null) ? (
                  paid ? (
                    t("Customers see this as the starting price.")
                  ) : (
                    t("Customers see this price on the look.")
                  )
                ) : (
                  <span data-testid="price-needs-country">
                    {t("Add your country in")}{" "}
                    <Link
                      href="/dashboard/settings/location"
                      className="cursor-pointer font-semibold text-link hover:underline active:opacity-70"
                    >
                      {t("Profile Location")}
                    </Link>{" "}
                    {t("to price a look in your own currency.")}
                    {paid
                      ? ` ${t("Until then, each request is quoted.")}`
                      : null}
                  </span>
                )
              }
            />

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

            <LineInput
              label={t("Turnaround")}
              suffix="days"
              inputMode="numeric"
              value={details.turnaround}
              onChange={(event) =>
                update({ turnaround: event.target.value.replace(/\D/g, "") })
              }
              maxLength={3}
            />
            <LineInput
              label={t("Fabric Notes")}
              value={details.fabricNotes}
              maxLength={FABRIC_MAX}
              onChange={(event) => update({ fabricNotes: event.target.value })}
            />
            <LineInput
              label={t("Alt Text")}
              value={details.altText}
              onChange={(event) => update({ altText: event.target.value })}
              helper={t(
                "Describes the photos for people using screen readers.",
              )}
            />

            <div className="flex gap-3 pb-6 pt-1">
              <Button
                kind="tonal"
                size="sm"
                className="h-11 flex-1"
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
                className="h-11 flex-1"
                disabled={!composer.canPublish || uploading}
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

      <CreatorDialog
        open={uploading}
        onOpenChange={(open) => {
          if (!open) composer.cancelPublish();
        }}
        title={t("Publishing")}
        width="sm"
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
      </CreatorDialog>

      <CreatorDialog
        open={composer.phase === "refused" && refused !== null}
        onOpenChange={(open) => {
          if (!open) composer.closeRefusal();
        }}
        title={t("Not Accepted")}
        width="sm"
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
      </CreatorDialog>
    </AppPage>
  );
}
