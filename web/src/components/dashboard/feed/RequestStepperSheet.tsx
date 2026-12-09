"use client";

// Request stepper (MI-10, flows/request.md §1): 3-step sheet — Measurements
// (snapshot picker + freshness warning) → Details (notes/budget/delivery/
// target date with soft warnings) → Review (snapshot expandable + legal
// line) → submit (Idempotency-Key) → confetti ≤800ms + "View order".
// Render-only: all state lives in useRequestStepper.
import { pickLocale } from "@/i18n/active";
import { useEffect, useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  Check,
  CreditCard,
  MapPin,
  Ruler,
  Shirt,
  StickyNote,
} from "lucide-react";
import type { DeliveryAddress, OrderChoice, Post } from "@/models";
import {
  currencySymbol,
  formatMoney,
  formatCm,
  inputToMinor,
  minorToInput,
} from "@/lib/format";
import { choiceLine } from "@/lib/order-choice";
import {
  useRequestStepper,
  type StepperDetails,
} from "@/controllers/use-request-stepper";
import { humanizeMeasureName } from "@/components/ui/ManualMeasureRow";
import { Button } from "@/components/ui/Button";
import { Chip } from "@/components/ui/Chip";
import type { LookOptions } from "@/models/repositories/orders-repo";
import { DateInput } from "@/components/ui/DateInput";
import { EmptyState } from "@/components/ui/EmptyState";
import { NoticeRow } from "@/components/ui/NoticeRow";
import { SessionRow } from "@/components/ui/SessionRow";
import { Sheet } from "@/components/ui/Sheet";
import { Bone } from "../orders/OrdersSkeletons";
import {
  LineField,
  PaneError,
  lineInputClass,
} from "@/components/dashboard/settings/PaneParts";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";

const STEPS = ["Measurements", "Delivery and notes", "Review"];
const STEP_TITLES = [
  "Pick a Measurement Snapshot",
  "Delivery and Notes",
  "Review Your Request",
];

/** Delivery fields a person fills; the rest come from their last order. */
const EXTRA_DELIVERY: { key: keyof DeliveryAddress; label: string }[] = [
  { key: "phone", label: N_("Phone") },
  { key: "state", label: N_("State") },
  { key: "country", label: N_("Country") },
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
  const { account } = useAuth();
  const location = account?.profile_location;
  const stepper = useRequestStepper(
    post,
    {
      ...(account ? { recipient_name: account.display_name } : {}),
      ...(location
        ? {
            city: location.city,
            state: location.state,
            country: location.country,
          }
        : {}),
    },
    choice,
  );
  const router = useRouter();
  const needsMeasuring =
    post !== null &&
    !stepper.sessionsLoading &&
    !stepper.sessionsError &&
    stepper.sessions.length === 0;
  // R7: the first Request with no measurements opens the capture, which
  // returns here once saved.
  useEffect(() => {
    if (!needsMeasuring) return;
    onOpenChange(false);
    router.push(
      `/dashboard/measure?capture=1&next=${encodeURIComponent(window.location.pathname)}`,
    );
  }, [needsMeasuring, onOpenChange, router]);
  const [snapshotOpen, setSnapshotOpen] = useState(false);

  const close = (open: boolean) => {
    onOpenChange(open);
    if (!open) stepper.reset();
  };

  if (!post) return null;

  const {
    step,
    sessions,
    sessionsLoading,
    sessionsError,
    reloadSessions,
    selectedSessionId,
    setSelectedSessionId,
    selectedSession,
    details,
    setDetails,
    look,
    staleWarning,
    budgetWarning,
    turnaroundWarning,
    canContinue,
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
  const duplicate = failure?.code === "duplicate_request";

  return (
    <Sheet
      open={post !== null}
      onOpenChange={close}
      title={createdOrder ? t("Request Sent") : t("Request This Outfit")}
      centered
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
          <Link
            href={`/dashboard/orders/${createdOrder.id}`}
            className="inline-flex h-10 cursor-pointer items-center justify-center rounded-card bg-raised px-5 text-body font-bold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none"
          >
            {t("View Order")}
          </Link>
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
                  {STEP_TITLES[0]}
                </span>
                <span className="mt-1 block text-body text-text-2">
                  {t("Choose the measurements the designer will use.")}
                </span>
              </legend>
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
              {sessionsLoading ? (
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
              ) : sessionsError ? (
                <PaneError
                  title={t("Couldn't load your measurements")}
                  onRetry={reloadSessions}
                />
              ) : sessions.length === 0 ? (
                <EmptyState
                  context="vault"
                  line={t(
                    "You need measurements first — capture or enter them on the Measure tab.",
                  )}
                  ctaLabel={t("Measure Now")}
                  onCta={() => router.push("/dashboard/measure?capture=1")}
                />
              ) : (
                <ul
                  className="flex flex-col"
                  role="radiogroup"
                  aria-label={t("Measurement snapshots")}
                >
                  {sessions.map((session) => (
                    <li key={session.id}>
                      <SessionRow
                        session={session}
                        context="picker"
                        selected={session.id === selectedSessionId}
                        onSelect={() => setSelectedSessionId(session.id)}
                      />
                    </li>
                  ))}
                </ul>
              )}
            </fieldset>
          ) : null}

          {step === 1 ? (
            <DeliveryStep
              post={post}
              details={details}
              look={look}
              setDetail={setDetail}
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
                  title={post.caption.split(" — ")[0]!}
                  subtitle={`${post.designer.username}${
                    post.base_price_cents !== null
                      ? ` · ${formatMoney(post.base_price_cents, post.currency)}`
                      : " · quote on request"
                  }`}
                />
                {selectedSession ? (
                  <>
                    <SettingsRow
                      icon={Ruler}
                      title={t("Snapshot · {count} values", {
                        count: selectedSession.measurements.length,
                      })}
                      subtitle={t("{date} · scan", {
                        date: new Intl.DateTimeFormat(pickLocale("en-US"), {
                          dateStyle: "medium",
                        }).format(new Date(selectedSession.created_at)),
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
                        {selectedSession.measurements.map((m) => (
                          <li
                            key={m.id}
                            className="flex justify-between py-1 text-body"
                          >
                            <span className="text-text-2">
                              {humanizeMeasureName(m.name)}
                            </span>
                            <span className="tnum text-text">
                              {formatCm(m.value_cm)}
                            </span>
                          </li>
                        ))}
                      </ul>
                    ) : null}
                  </>
                ) : null}
                <SettingsRow
                  icon={MapPin}
                  title={details.delivery.recipient_name ?? ""}
                  subtitle={[details.delivery.line1, details.delivery.city]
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
                {t(
                  "Measurements are AI-assisted estimates — confirm critical fits. Your measurements are shared only with this designer, for this order.",
                )}
              </p>
            </div>
          ) : null}

          <footer className="sticky bottom-0 bg-bg-elev pb-2 pt-3">
            {duplicate ? (
              <Button
                kind="gradient-primary"
                className="w-full"
                onClick={() => router.push("/dashboard/orders")}
              >
                {t("View Orders")}
              </Button>
            ) : step < 2 ? (
              <Button
                kind={canContinue ? "gradient-primary" : "tonal"}
                className="w-full"
                disabled={!canContinue}
                onClick={next}
              >
                {t("Continue")}
              </Button>
            ) : (
              <Button
                kind={submitting ? "tonal" : "gradient-primary"}
                className="w-full"
                loading={false}
                disabled={submitting}
                onClick={() => void submit()}
                data-testid="stepper-submit"
              >
                {submitting ? t("Submitting…") : t("Submit Request")}
              </Button>
            )}
          </footer>
        </div>
      )}
    </Sheet>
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
  budgetWarning,
  turnaroundWarning,
}: {
  post: Post;
  details: StepperDetails;
  look: LookOptions;
  setDetail: <K extends keyof StepperDetails>(
    key: K,
    value: StepperDetails[K],
  ) => void;
  budgetWarning: boolean;
  turnaroundWarning: boolean;
}) {
  const t = useT();
  // The fields the last order did not fill stay on the form while typing.
  const [extra] = useState(() =>
    EXTRA_DELIVERY.filter(({ key }) => !details.delivery[key]),
  );
  const setAddress = (key: keyof DeliveryAddress, value: string) =>
    setDetail("delivery", { ...details.delivery, [key]: value });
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
      <LineField label={t("Recipient Name")}>
        {({ id }) => (
          <input
            id={id}
            placeholder={t("Full name")}
            autoComplete="name"
            value={details.delivery.recipient_name ?? ""}
            onChange={(e) => setAddress("recipient_name", e.target.value)}
            className={lineInputClass()}
          />
        )}
      </LineField>
      <LineField label={t("Address")}>
        {({ id }) => (
          <input
            id={id}
            placeholder={t("Street address")}
            autoComplete="street-address"
            value={details.delivery.line1 ?? ""}
            onChange={(e) => setAddress("line1", e.target.value)}
            className={lineInputClass()}
          />
        )}
      </LineField>
      <LineField label={t("City")}>
        {({ id }) => (
          <input
            id={id}
            placeholder={t("City")}
            autoComplete="address-level2"
            value={details.delivery.city ?? ""}
            onChange={(e) => setAddress("city", e.target.value)}
            className={lineInputClass()}
          />
        )}
      </LineField>
      {extra.map(({ key, label }) => (
        <LineField key={key} label={label}>
          {({ id }) => (
            <input
              id={id}
              placeholder={label}
              value={details.delivery[key] ?? ""}
              onChange={(e) => setAddress(key, e.target.value)}
              className={lineInputClass()}
            />
          )}
        </LineField>
      ))}
      <LineField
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
            <input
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
      </LineField>
      {budgetWarning ? (
        <NoticeRow
          icon="alert"
          title={t("Your budget is below the base price")}
          line={t("The designer may decline or quote higher.")}
          className="-mx-4 py-0"
        />
      ) : null}
      <LineField label={t("Target date (optional)")}>
        {() => (
          <DateInput
            aria-label={t("Target date")}
            value={details.targetDate ? new Date(details.targetDate) : null}
            onChange={(date) =>
              setDetail(
                "targetDate",
                date ? date.toISOString().slice(0, 10) : null,
              )
            }
            minDate={new Date()}
          />
        )}
      </LineField>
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
        <LineField label={t("Notes")}>
          {({ id }) => (
            <input
              id={id}
              placeholder={t("Anything the designer should know")}
              maxLength={500}
              value={details.notes}
              onChange={(e) => setDetail("notes", e.target.value)}
              className={lineInputClass()}
            />
          )}
        </LineField>
      </div>
    </div>
  );
}
