"use client";

// Request stepper (MI-10, flows/request.md §1): 3-step sheet — Measurements
// (what the order takes from the vault + freshness warning) → Details (notes/budget/delivery/
// target date with soft warnings) → Review (snapshot expandable + legal
// line) → submit (Idempotency-Key) → confetti ≤800ms + "View order".
// Render-only: all state lives in useRequestStepper.
import { ButtonLink } from "@/components/ui/Button";
import { AddressFieldset } from "@/components/ui/AddressFieldset";
import { Field } from "@/components/ui/FormRow";
import { Input, BareInput } from "@/components/ui/Input";
import type { AddressErrors } from "@/lib/address-errors";
import { pickLocale } from "@/i18n/active";
import { useCallback, useEffect, useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import { useRouter } from "next/navigation";
import {
  Check,
  CreditCard,
  MapPin,
  Ruler,
  Shirt,
  StickyNote,
} from "@/components/icons";
import type {
  DeliveryAddress,
  OrderChoice,
  OrderMeasurement,
  Post,
  SnapshotValue,
} from "@/models";
import {
  currencySymbol,
  formatMoney,
  formatCm,
  inputToMinor,
  minorToInput,
} from "@/lib/format";
import { choiceLine } from "@/lib/order-choice";
import { browserRegion } from "@/lib/region";
import { regionName } from "@/models/entities/reference";
import { lookName } from "@/components/dashboard/try-on/look-name";
import {
  useRequestStepper,
  type StepperDetails,
} from "@/controllers/use-request-stepper";
import {
  humanizeMeasureName,
  measureLabel,
} from "@/components/ui/ManualMeasureRow";
import { Button } from "@/components/ui/Button";
import { Chip } from "@/components/ui/Chip";
import type { LookOptions } from "@/models/repositories/orders-repo";
import { parseYmd, ymd } from "@/components/ads/calendar-days";
import { DateInput } from "@/components/ui/DateInput";
import { EmptyState } from "@/components/ui/EmptyState";
import { NoticeRow } from "@/components/ui/NoticeRow";
import {
  LessCertainDot,
  LessCertainNote,
  PhotoEstimateNote,
} from "@/components/ui/AccuracyDisclaimer";
import { useUnits } from "@/controllers/use-units";
import { Sheet } from "@/components/ui/Sheet";
import { Bone } from "@/components/ui/Skeleton";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

const STEPS = ["Measurements", "Delivery and notes", "Review"];
const STEP_TITLES = [
  "Your Measurements",
  "Delivery and Notes",
  "Review Your Request",
];

export interface RequestStepperSheetProps {
  post: Post | null;
  /** From Try On: the fabric and colour the order carries (R14). */
  choice?: OrderChoice;
  onOpenChange: (open: boolean) => void;
}

/** MI-10 success confetti — 12 accent dots, ≤800ms, reduced-motion safe. */
function ConfettiBurst() {
  return (
    <div
      aria-hidden
      data-testid="confetti"
      className="pointer-events-none absolute inset-0 overflow-hidden motion-reduce:hidden"
    >
      {Array.from({ length: 12 }, (_, i) => (
        <span
          key={i}
          className="absolute start-1/2 top-1/3 h-2 w-2 rounded-full"
          style={{
            background:
              i % 2 === 0 ? "var(--ap-accent-start)" : "var(--ap-accent-end)",
            animation: `ap-confetti 0.8s var(--ap-ease-exit) forwards`,
            transform: `rotate(${i * 30}deg)`,
          }}
        />
      ))}
      <style>{`@keyframes ap-confetti { to { translate: 0 -96px; opacity: 0; scale: 0.4; } }`}</style>
    </div>
  );
}

export function RequestStepperSheet({
  post,
  choice,
  onOpenChange,
}: RequestStepperSheetProps) {
  const t = useT();
  const unit = useUnits().system === "metric" ? "cm" : "in";
  const { account } = useAuth();
  const location = account?.profile_location;
  // A display name that is only the email's first part is not a name to deliver to.
  const emailName = account?.email?.split("@")[0]?.toLowerCase();
  const name = account?.display_name?.trim();
  const recipient = name && name.toLowerCase() !== emailName ? name : null;
  // The country starts on the account's own, else the browser's region; never a fixed one.
  const region = browserRegion();
  const stepper = useRequestStepper(
    post,
    {
      ...(recipient ? { recipient_name: recipient } : {}),
      ...(location
        ? {
            city: location.city,
            state: location.state,
            country: location.country,
          }
        : region
          ? { country: region }
          : {}),
    },
    choice,
  );
  const router = useRouter();
  const needsMeasuring =
    post !== null &&
    !stepper.measuresLoading &&
    !stepper.measuresError &&
    stepper.measures.length === 0;
  // R7: the first Request with no measurements opens the capture, which
  // returns here once saved.
  const measure = useCallback(() => {
    onOpenChange(false);
    router.push(
      `/dashboard/measure?capture=1&next=${encodeURIComponent(window.location.pathname)}`,
    );
  }, [onOpenChange, router]);
  useEffect(() => {
    if (needsMeasuring) measure();
  }, [needsMeasuring, measure]);
  const [snapshotOpen, setSnapshotOpen] = useState(false);

  const close = (open: boolean) => {
    onOpenChange(open);
    if (!open) stepper.reset();
  };

  if (!post) return null;

  const {
    step,
    offered,
    missing,
    measures,
    pickPhoto,
    measuresLoading,
    measuresError,
    reloadMeasures,
    details,
    setDetails,
    setDelivery,
    addressErrors,
    look,
    staleWarning,
    budgetWarning,
    turnaroundWarning,
    canContinue,
    missingDelivery,
    next,
    back,
    submit,
    submitting,
    failure,
    createdOrder,
  } = stepper;

  const setDetail = <K extends keyof StepperDetails>(
    key: K,
    value: StepperDetails[K],
  ) => setDetails({ ...details, [key]: value });
  const fromPhoto = measures.some((m) => m.source === "pipeline");
  const duplicate = failure?.code === "duplicate_request";
  // The outfit being requested, named on the first step and again on the review.
  const lookSubtitle = `${post.designer.username}${
    post.base_price_cents !== null
      ? ` · ${formatMoney(post.base_price_cents, post.currency)}`
      : " · quote on request"
  }`;
  const footer = createdOrder ? undefined : duplicate ? (
    <Button
      kind="primary"
      className="w-full"
      onClick={() => router.push("/dashboard/orders")}
    >
      {t("View Orders")}
    </Button>
  ) : step < 2 ? (
    <>
      {step === 1 && missingDelivery.length > 0 ? (
        <p
          className="pb-2 text-center text-caption text-text-2"
          data-testid="stepper-missing"
        >
          {t("Still needed: {fields}", {
            fields: missingDelivery.map((label) => t(label)).join(", "),
          })}
        </p>
      ) : null}
      <Button
        kind={canContinue ? "primary" : "secondary"}
        className="w-full"
        disabled={!canContinue}
        onClick={next}
      >
        {t("Continue")}
      </Button>
    </>
  ) : (
    <Button
      kind={submitting ? "secondary" : "primary"}
      className="w-full"
      loading={false}
      disabled={submitting}
      onClick={() => void submit()}
      data-testid="stepper-submit"
    >
      {submitting ? t("Submitting…") : t("Submit Request")}
    </Button>
  );

  return (
    <Sheet
      open={post !== null}
      onOpenChange={close}
      title={createdOrder ? t("Request Sent") : t("Request This Outfit")}
      centered
      fullOnPhone
      fixedHeight
      footer={footer}
      onBack={!createdOrder && step > 0 ? back : undefined}
      stepper={
        createdOrder
          ? undefined
          : { steps: STEPS, current: step, label: N_("New Request") }
      }
    >
      {createdOrder ? (
        <section
          aria-label={t("Request submitted")}
          className="relative flex flex-col items-center gap-4 py-8 text-center"
        >
          <ConfettiBurst />
          <span
            aria-hidden
            className="grid size-[60px] place-items-center rounded-pill bg-accent-tint text-accent"
          >
            <Check size={24} />
          </span>
          <h3 className="font-display text-body-lg font-bold text-text">
            {t("Request sent")}
          </h3>
          <p className="max-w-sm text-body text-text-2">
            {createdOrder.designer.username}{" "}
            {t("has your measurements for order #")}
            {createdOrder.order_number} {t("— you'll hear back with a quote.")}
          </p>
          <ButtonLink
            kind="secondary"
            size="md"
            href={`/dashboard/orders/${createdOrder.id}`}
            className="focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
          >
            {t("View Order")}
          </ButtonLink>
        </section>
      ) : (
        <div className="flex flex-col gap-3">
          {failure ? (
            <NoticeRow
              icon="alert"
              tone={duplicate ? "warn" : "error"}
              role="alert"
              title={
                duplicate
                  ? t("You already have an open request for this outfit.")
                  : t("Couldn't send your request")
              }
              line={
                duplicate
                  ? t("Open it from your orders to follow up.")
                  : failure.code === "network_failed" ||
                      failure.code === "unknown_error"
                    ? t("Check your connection and try again.")
                    : failure.message
              }
              className="-mx-4 py-0"
            />
          ) : null}

          {step === 0 ? (
            <fieldset
              className="flex flex-col gap-0"
              data-testid="stepper-step-1"
            >
              <legend className="pb-2">
                <span className="block font-display text-body-lg font-bold text-text">
                  {t("resultsHeading")}
                </span>
                <span className="mt-1 block text-body text-text-2">
                  {t("orderMeasuresNewest")}
                </span>
              </legend>
              <div className="-mx-4 pb-2">
                <SettingsRow
                  icon={Shirt}
                  title={lookName(post.caption)}
                  subtitle={lookSubtitle}
                  testId="stepper-look"
                />
              </div>
              {!look.takesRequests ? (
                <NoticeRow
                  icon="alert"
                  tone="warn"
                  title={t("This designer isn't taking requests yet")}
                  className="-mx-4"
                  testId="stepper-unavailable"
                />
              ) : null}
              {staleWarning ? (
                <NoticeRow
                  icon="alert"
                  title={t("This snapshot is over 90 days old")}
                  line={t(
                    "Your fit may have changed. A new scan gives the best result.",
                  )}
                  className="-mx-4"
                />
              ) : null}
              {measuresLoading ? (
                <div
                  role="status"
                  aria-busy="true"
                  aria-label={t("Loading")}
                  className="flex flex-col"
                >
                  {Array.from({ length: 3 }, (_, i) => (
                    <div
                      key={i}
                      className="flex items-center gap-3 border-b border-border py-4"
                    >
                      <Bone className="size-6 shrink-0 rounded-pill" />
                      <div className="flex flex-1 flex-col gap-2">
                        <Bone className="h-3 w-[110px] rounded-pill" />
                        <Bone className="h-3 w-[200px] max-w-full rounded-pill" />
                      </div>
                      <Bone className="h-6 w-16 shrink-0 rounded-pill" />
                    </div>
                  ))}
                </div>
              ) : measuresError ? (
                <ErrorState
                  fill
                  title={t("Couldn't load your measurements")}
                  onRetry={reloadMeasures}
                />
              ) : measures.length === 0 ? (
                <EmptyState
                  context="vault"
                  line={t(
                    "You need measurements first — capture or enter them on the Measure tab.",
                  )}
                  ctaLabel={t("Measure Now")}
                  onCta={() => router.push("/dashboard/measure?capture=1")}
                />
              ) : (
                <>
                  {fromPhoto ? <PhotoEstimateNote className="pb-1" /> : null}
                  <LessCertainNote values={measures} className="pb-1" />
                  <ul data-testid="stepper-measures">
                    {offered.map((m, i) => (
                      <MeasureLine
                        key={m.name}
                        offered={m}
                        sent={measures[i]}
                        unit={unit}
                        onPickPhoto={(photo) => pickPhoto(m.name, photo)}
                      />
                    ))}
                  </ul>
                  {missing.length > 0 ? (
                    <div className="flex flex-col items-start gap-2 pt-3">
                      <p
                        className="text-body text-text-2"
                        data-testid="stepper-not-measured"
                      >
                        {t("orderMeasuresMissing", {
                          names: missing.map(humanizeMeasureName).join(", "),
                        })}
                      </p>
                      <Button kind="secondary" size="md" onClick={measure}>
                        {t("orderMeasuresAdd")}
                      </Button>
                    </div>
                  ) : null}
                </>
              )}
            </fieldset>
          ) : null}

          {step === 1 ? (
            <DeliveryStep
              post={post}
              details={details}
              look={look}
              setDetail={setDetail}
              setDelivery={setDelivery}
              addressErrors={addressErrors}
              budgetWarning={budgetWarning}
              turnaroundWarning={turnaroundWarning}
            />
          ) : null}

          {step === 2 ? (
            <div className="flex flex-col" data-testid="stepper-step-3">
              <h3 className="pb-1 font-display text-body-lg font-bold text-text">
                {STEP_TITLES[2]}
              </h3>
              <div className="-mx-4 flex flex-col">
                <SettingsRow
                  icon={Shirt}
                  title={lookName(post.caption)}
                  subtitle={lookSubtitle}
                />
                <SettingsRow
                  icon={Ruler}
                  title={t("Snapshot · {count} values", {
                    count: measures.length,
                  })}
                  chevron
                  onClick={() => setSnapshotOpen((v) => !v)}
                  testId="snapshot-toggle"
                />
                {snapshotOpen ? (
                  <ul
                    aria-label={t("Snapshot values")}
                    className="border-t border-border px-4 py-2"
                  >
                    {measures.map((m, i) => (
                      <MeasureLine
                        key={m.name}
                        offered={offered[i]}
                        sent={m}
                        unit={unit}
                      />
                    ))}
                  </ul>
                ) : null}
                <SettingsRow
                  icon={MapPin}
                  title={details.delivery.recipient_name ?? ""}
                  subtitle={[
                    details.delivery.line1,
                    details.delivery.city,
                    details.delivery.state,
                    details.delivery.postal_code,
                    details.delivery.country
                      ? regionName(details.delivery.country)
                      : null,
                  ]
                    .filter(Boolean)
                    .join(", ")}
                />
                {choiceLine(choice) ? (
                  <SettingsRow
                    icon={Shirt}
                    title={tNow("Fabric and Colour")}
                    subtitle={choiceLine(choice)}
                  />
                ) : null}
                {details.notes ? (
                  <SettingsRow
                    icon={StickyNote}
                    title={t("Notes")}
                    subtitle={details.notes}
                  />
                ) : null}
                <SettingsRow
                  icon={CreditCard}
                  title={t("Budget")}
                  subtitle={
                    details.budgetCents !== null
                      ? formatMoney(details.budgetCents, post.currency)
                      : t("Open to quote")
                  }
                />
              </div>
              <p className="pt-2 text-micro text-text-2">
                {!fromPhoto
                  ? t(
                      "Your measurements are shared only with this designer, for this order.",
                    )
                  : t(
                      "Measurements are AI-assisted estimates — confirm critical fits. Your measurements are shared only with this designer, for this order.",
                    )}
              </p>
            </div>
          ) : null}
        </div>
      )}
    </Sheet>
  );
}

/** How a value was measured and when: "Manual · Dec 29, 2026". */
function measuredHow(value: SnapshotValue, t: ReturnType<typeof useT>): string {
  return [
    t(value.source === "pipeline" ? "vaultSessionScan" : "measureSourceManual"),
    value.measured_at
      ? new Intl.DateTimeFormat(pickLocale("en-US"), {
          dateStyle: "medium",
        }).format(new Date(value.measured_at))
      : "",
  ]
    .filter(Boolean)
    .join(" · ");
}

/** One measure the order sends; where a newer photo reading exists beside a typed value, the two are offered as chips. */
function MeasureLine({
  offered,
  sent,
  unit,
  onPickPhoto,
}: {
  offered: OrderMeasurement;
  sent: SnapshotValue;
  unit: "cm" | "in";
  onPickPhoto?: (photo: boolean) => void;
}) {
  const t = useT();
  const name = measureLabel(offered);
  return (
    <li className="flex flex-col gap-2 border-b border-border py-2 last:border-0">
      <div className="flex items-baseline justify-between gap-3">
        <span className="flex items-center gap-2 text-body text-text">
          {name}
          {sent.less_certain ? <LessCertainDot /> : null}
        </span>
        <span className="text-end">
          <span className="tnum block text-body text-text">
            {formatCm(sent.value_cm, unit)}
          </span>
          <span className="block text-micro text-text-2">
            {measuredHow(sent, t)}
          </span>
        </span>
      </div>
      {offered.photo && onPickPhoto ? (
        <div role="group" aria-label={name} className="flex flex-wrap gap-2">
          {[offered, offered.photo].map((value) => (
            <Chip
              key={value.source}
              label={`${t(value.source === "pipeline" ? "vaultSessionScan" : "measureSourceManual")} · ${formatCm(value.value_cm, unit)}`}
              kind={value.source === sent.source ? "selected" : "default"}
              aria-pressed={value.source === sent.source}
              onClick={() => onPickPhoto(value.source === "pipeline")}
            />
          ))}
        </div>
      ) : null}
    </li>
  );
}

/** One of the look's own options, picked from designed chips. */
function ChoiceRow({
  label,
  options,
  value,
  onPick,
}: {
  label: string;
  options: string[];
  value: string;
  onPick: (value: string) => void;
}) {
  return (
    <div role="group" aria-label={label} className="flex flex-col gap-2">
      <p className="text-micro text-text-2">{label}</p>
      <div className="flex flex-wrap gap-2">
        {options.map((option) => (
          <Chip
            key={option}
            label={option}
            kind={option === value ? "selected" : "default"}
            aria-pressed={option === value}
            onClick={() => onPick(option)}
          />
        ))}
      </div>
    </div>
  );
}

/** Step 2: underline fields, the way the Delivery and Notes frame draws them. */
function DeliveryStep({
  post,
  details,
  look,
  setDetail,
  setDelivery,
  addressErrors,
  budgetWarning,
  turnaroundWarning,
}: {
  post: Post;
  details: StepperDetails;
  look: LookOptions;
  setDelivery: (delivery: Partial<DeliveryAddress>) => void;
  addressErrors: AddressErrors;
  setDetail: <K extends keyof StepperDetails>(
    key: K,
    value: StepperDetails[K],
  ) => void;
  budgetWarning: boolean;
  turnaroundWarning: boolean;
}) {
  const t = useT();
  return (
    <div className="flex flex-col gap-3" data-testid="stepper-step-2">
      <h3 className="font-display text-body-lg font-bold text-text">
        {STEP_TITLES[1]}
      </h3>
      {look.fabrics.length > 0 ? (
        <ChoiceRow
          label={t("Fabric")}
          options={look.fabrics}
          value={details.fabric}
          onPick={(v) => setDetail("fabric", v)}
        />
      ) : null}
      {look.colours.length > 0 ? (
        <ChoiceRow
          label={t("Colour")}
          options={look.colours}
          value={details.colour}
          onPick={(v) => setDetail("colour", v)}
        />
      ) : null}
      <AddressFieldset
        context="delivery"
        value={details.delivery}
        onChange={setDelivery}
        errors={addressErrors}
      />
      <Field
        label={t("Budget")}
        helper={
          post.base_price_cents !== null
            ? t("Designer's base price is {money}", {
                money: formatMoney(post.base_price_cents, post.currency),
              })
            : undefined
        }
      >
        {({ id, describedBy }) => (
          <span className="flex items-center gap-2 border-b border-border focus-within:border-accent">
            <span aria-hidden className="text-body-lg text-text-2">
              {currencySymbol(post.currency)}
            </span>
            <BareInput
              id={id}
              aria-describedby={describedBy}
              inputMode="decimal"
              placeholder="0"
              value={minorToInput(details.budgetCents, post.currency)}
              onChange={(e) =>
                setDetail(
                  "budgetCents",
                  inputToMinor(e.target.value, post.currency),
                )
              }
              className="h-14 min-w-0 flex-1 bg-transparent text-body-lg text-text outline-none placeholder:text-text-2"
            />
          </span>
        )}
      </Field>
      {budgetWarning ? (
        <NoticeRow
          icon="alert"
          title={t("Your budget is below the base price")}
          line={t("The designer may decline or quote higher.")}
          className="-mx-4 py-0"
        />
      ) : null}
      <Field label={t("Target date (optional)")}>
        {() => (
          <DateInput
            aria-label={t("Target date")}
            value={details.targetDate ? parseYmd(details.targetDate) : null}
            onChange={(date) =>
              setDetail("targetDate", date ? ymd(date) : null)
            }
            minDate={new Date()}
          />
        )}
      </Field>
      {turnaroundWarning ? (
        <NoticeRow
          icon="alert"
          title={t("That date may be tight")}
          line={t(
            "The designer's typical turnaround is {turnaroundDays} days.",
            { turnaroundDays: post.turnaround_days },
          )}
          className="-mx-4 py-0"
        />
      ) : null}
      <div className="flex flex-col">
        <p className="text-micro text-text-2">{t("Optional")}</p>
        <Field label={t("Notes")}>
          {({ id }) => (
            <Input
              id={id}
              placeholder={t("Anything the designer should know")}
              maxLength={500}
              value={details.notes}
              onChange={(e) => setDetail("notes", e.target.value)}
            />
          )}
        </Field>
      </div>
    </div>
  );
}
