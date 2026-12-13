"use client";

// Request-stepper controller (MI-10, flows/request.md §1): three steps —
// Measurements (vault snapshot picker) → Details (notes/budget/delivery/
// target date) → Review → submit with an Idempotency-Key per stepper
// session (exactly-one request under retry). Owns every stepper state; the
// sheet view renders from it.
import { useCallback, useEffect, useMemo, useState } from "react";
import type {
  OrderChoice,
  CommissionRequest,
  DeliveryAddress,
  MeasurementSession,
  Post,
} from "@/models";
import { freshnessOf } from "@/models";
import { ApiError } from "@/lib/api";
import {
  ordersRepo,
  type LookOptions,
} from "@/models/repositories/orders-repo";
import { vaultRepo } from "@/models/repositories/vault-repo";
import { choiceLine } from "@/lib/order-choice";
import { fieldErrors, type AddressErrors } from "@/lib/address-errors";
import { uuid } from "@/lib/uuid";
import { isoCountryCode } from "@/models/entities/reference";
import { N_ } from "@/i18n/marker";

export type StepperStep = 0 | 1 | 2;

export interface StepperDetails {
  notes: string;
  fabric: string;
  colour: string;
  budgetCents: number | null;
  targetDate: string | null;
  delivery: Partial<DeliveryAddress>;
}

export interface StepperFailure {
  code: string;
  message: string;
}

const REQUIRED_DELIVERY: { key: keyof DeliveryAddress; label: string }[] = [
  { key: "recipient_name", label: N_("Recipient name") },
  { key: "phone", label: N_("Phone") },
  { key: "line1", label: N_("Address line 1") },
  { key: "city", label: N_("City") },
  { key: "state", label: N_("State") },
  { key: "country", label: N_("Country") },
];

/** An earlier order's or the account's country text as its ISO code, which the API checks. */
function withCountryCode(
  delivery: Partial<DeliveryAddress>,
): Partial<DeliveryAddress> {
  return delivery.country
    ? { ...delivery, country: isoCountryCode(delivery.country) }
    : delivery;
}

/** Soft warning: target date earlier than the designer's turnaround —
 * module fn keeps the clock read out of render scope. */
function isTurnaroundTight(
  post: Post | null,
  targetDate: string | null,
): boolean {
  if (!post || !targetDate) return false;
  const minimum = Date.now() + post.turnaround_days * 86_400_000;
  return new Date(targetDate).getTime() < minimum;
}

export function useRequestStepper(
  post: Post | null,
  prefill: Partial<DeliveryAddress> = {},
  choice?: OrderChoice,
) {
  // What the account already holds fills the form when there is no earlier
  // order to copy; read once, when the stepper mounts.
  const [accountDelivery] = useState(prefill);
  const [step, setStep] = useState<StepperStep>(0);
  const [sessions, setSessions] = useState<MeasurementSession[]>([]);
  const [sessionsLoaded, setSessionsLoaded] = useState(false);
  const [sessionsError, setSessionsError] = useState(false);
  const [sessionsAttempt, setSessionsAttempt] = useState(0);
  const [selectedSessionId, setSelectedSessionId] = useState<string | null>(
    null,
  );
  const [details, setDetails] = useState<StepperDetails>({
    notes: "",
    fabric: "",
    colour: "",
    budgetCents: null,
    targetDate: null,
    delivery: {},
  });
  const [look, setLook] = useState<LookOptions>({
    fabrics: [],
    colours: [],
    takesRequests: true,
  });
  const [submitting, setSubmitting] = useState(false);
  const [failure, setFailure] = useState<StepperFailure | null>(null);
  // The API's per-field answer to a refused address, kept until a field is edited.
  const [addressErrors, setAddressErrors] = useState<AddressErrors>({});
  const [createdOrder, setCreatedOrder] = useState<CommissionRequest | null>(
    null,
  );
  // One idempotency key per stepper session (flows/request.md submit rule).
  const [idempotencyKey, setIdempotencyKey] = useState(() => uuid());

  const active = post !== null;
  const postId = post?.id;

  // Loading is derived (react-hooks/set-state-in-effect): the sheet is open
  // while a post is set and data settles only in promise callbacks.
  const sessionsLoading = active && !sessionsLoaded;

  // Step 1 data: complete vault sessions, latest preselected; step 2
  // delivery pre-fills from the most recent order (pages.md C5 note).
  useEffect(() => {
    if (!active || !postId) return;
    let cancelled = false;
    vaultRepo.sessions().then(
      (page) => {
        if (cancelled) return;
        const complete = page.items.filter((s) => s.status === "complete");
        setSessions(complete);
        setSelectedSessionId((prev) => prev ?? complete[0]?.id ?? null);
        setSessionsError(false);
        setSessionsLoaded(true);
      },
      () => {
        if (cancelled) return;
        setSessionsError(true);
        setSessionsLoaded(true);
      },
    );
    ordersRepo.lookOptions(postId).then(
      (options) => {
        if (cancelled) return;
        setLook(options);
        setDetails((d) => ({
          ...d,
          fabric: d.fabric || options.fabrics[0] || "",
          colour: d.colour || options.colours[0] || "",
        }));
      },
      () => {},
    );
    ordersRepo.list("customer").then(
      (page) => {
        if (cancelled) return;
        const last = page.items[0];
        setDetails((d) =>
          Object.keys(d.delivery).length === 0
            ? {
                ...d,
                delivery: withCountryCode(
                  last ? last.delivery : accountDelivery,
                ),
              }
            : d,
        );
      },
      () => {
        if (cancelled) return;
        setDetails((d) =>
          Object.keys(d.delivery).length === 0
            ? { ...d, delivery: withCountryCode(accountDelivery) }
            : d,
        );
      },
    );
    return () => {
      cancelled = true;
    };
  }, [active, postId, sessionsAttempt, accountDelivery]);

  /** Read the vault again after a failed read of the snapshots. */
  const reloadSessions = useCallback(() => {
    setSessionsLoaded(false);
    setSessionsError(false);
    setSessionsAttempt((n) => n + 1);
  }, []);

  const selectedSession = useMemo(
    () => sessions.find((s) => s.id === selectedSessionId) ?? null,
    [sessions, selectedSessionId],
  );

  /** Step-1 freshness warning (>90d — warn, never block). */
  const staleWarning =
    selectedSession !== null &&
    freshnessOf(selectedSession.created_at) === "stale";

  /** Soft warning: budget below the designer's base price. */
  const budgetWarning =
    post?.base_price_cents != null &&
    details.budgetCents !== null &&
    details.budgetCents < post.base_price_cents;

  const turnaroundWarning = useMemo(
    () => isTurnaroundTight(post, details.targetDate),
    [post, details.targetDate],
  );

  // The required fields still empty, named for the hint under Continue.
  const missingDelivery = REQUIRED_DELIVERY.filter(
    ({ key }) => (details.delivery[key] ?? "").toString().trim().length === 0,
  ).map(({ label }) => label);
  const deliveryComplete = missingDelivery.length === 0;

  const canContinue =
    step === 0
      ? selectedSession !== null && look.takesRequests
      : step === 1
        ? deliveryComplete
        : true;

  const next = useCallback(() => {
    setFailure(null);
    setStep((s) => (s < 2 ? ((s + 1) as StepperStep) : s));
  }, []);
  const back = useCallback(() => {
    setFailure(null);
    setStep((s) => (s > 0 ? ((s - 1) as StepperStep) : s));
  }, []);

  /** Writes the delivery fields; an edited field loses its error. */
  const setDelivery = (delivery: Partial<DeliveryAddress>) => {
    const kept = { ...addressErrors };
    for (const key of Object.keys(kept) as (keyof DeliveryAddress)[]) {
      if (delivery[key] !== details.delivery[key]) delete kept[key];
    }
    setAddressErrors(kept);
    setDetails({ ...details, delivery });
  };

  const reset = useCallback(() => {
    setStep(0);
    setFailure(null);
    setCreatedOrder(null);
    setSubmitting(false);
    setIdempotencyKey(uuid());
  }, []);

  const submit = useCallback(async () => {
    if (!post || !selectedSessionId || submitting) return;
    setSubmitting(true);
    setFailure(null);
    setAddressErrors({});
    try {
      const order = await ordersRepo.create(
        post.id,
        {
          session_id: selectedSessionId,
          notes:
            [choiceLine(choice), details.notes].filter(Boolean).join("\n") ||
            undefined,
          ...(choice?.fabric?.id ? { fabric_id: choice.fabric.id } : {}),
          ...(choice?.colour?.id ? { colour_id: choice.colour.id } : {}),
          fabric: details.fabric || undefined,
          colour: details.colour || undefined,
          budget_cents: details.budgetCents ?? undefined,
          target_date: details.targetDate ?? undefined,
          delivery: details.delivery as DeliveryAddress,
        },
        idempotencyKey,
      );
      setCreatedOrder(order);
    } catch (e) {
      // Failure taxonomy per flows/request.md §1.
      if (e instanceof ApiError) {
        setFailure({ code: e.code, message: e.message });
        if (e.code === "address_invalid") {
          // The fields the API named are corrected where they are drawn.
          setAddressErrors(fieldErrors(e));
          setStep(1);
        }
        if (e.code === "snapshot_invalid") {
          // Session vanished between steps — back to the picker, refreshed.
          setStep(0);
          setSelectedSessionId(null);
          const page = await vaultRepo.sessions().catch(() => null);
          if (page) {
            const complete = page.items.filter((s) => s.status === "complete");
            setSessions(complete);
            setSelectedSessionId(complete[0]?.id ?? null);
          }
        }
      } else {
        setFailure({
          code: "network_failed",
          message: N_("Something went wrong — try again."),
        });
      }
    } finally {
      setSubmitting(false);
    }
  }, [post, selectedSessionId, details, idempotencyKey, submitting, choice]);

  return {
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
    setDelivery,
    addressErrors,
    look,
    staleWarning,
    budgetWarning,
    turnaroundWarning,
    deliveryComplete,
    missingDelivery,
    canContinue,
    next,
    back,
    reset,
    submit,
    submitting,
    failure,
    createdOrder,
  };
}
