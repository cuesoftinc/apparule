"use client";

// Request-stepper controller (MI-10, flows/request.md §1): three steps —
// Measurements (what the order takes from the vault) → Details (notes/budget/delivery/
// target date) → Review → submit with an Idempotency-Key per stepper
// session (exactly-one request under retry). Owns every stepper state; the
// sheet view renders from it.
import { useCallback, useEffect, useMemo, useState } from "react";
import type {
  OrderChoice,
  CommissionRequest,
  DeliveryAddress,
  OrderMeasurements,
  Post,
} from "@/models";
import { freshnessOf } from "@/models";
import { ApiError } from "@/lib/api";
import {
  ordersRepo,
  type LookOptions,
} from "@/models/repositories/orders-repo";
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

const EMPTY: OrderMeasurements = { measurements: [], missing: [] };

export function useRequestStepper(
  post: Post | null,
  prefill: Partial<DeliveryAddress> = {},
  choice?: OrderChoice,
) {
  // What the account already holds fills the form when there is no earlier
  // order to copy; read once, when the stepper mounts.
  const [accountDelivery] = useState(prefill);
  const [step, setStep] = useState<StepperStep>(0);
  const [vault, setVault] = useState<OrderMeasurements>(EMPTY);
  const [measuresLoaded, setMeasuresLoaded] = useState(false);
  const [measuresError, setMeasuresError] = useState(false);
  const [measuresAttempt, setMeasuresAttempt] = useState(0);
  // Measures whose newer photo reading was picked over the typed value.
  const [photoPicked, setPhotoPicked] = useState<string[]>([]);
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
  const measuresLoading = active && !measuresLoaded;

  // Step 1 data: the newest value of each measure, as the API picks it; step 2
  // delivery pre-fills from the most recent order (pages.md C5 note).
  useEffect(() => {
    if (!active || !postId) return;
    let cancelled = false;
    ordersRepo.measurements().then(
      (found) => {
        if (cancelled) return;
        setVault(found);
        setMeasuresError(false);
        setMeasuresLoaded(true);
      },
      () => {
        if (cancelled) return;
        setMeasuresError(true);
        setMeasuresLoaded(true);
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
  }, [active, postId, measuresAttempt, accountDelivery]);

  /** Read the vault again after a failed read of the measurements. */
  const reloadMeasures = useCallback(() => {
    setMeasuresLoaded(false);
    setMeasuresError(false);
    setMeasuresAttempt((n) => n + 1);
  }, []);

  /** The values the order sends, the photo reading in place of a typed one where it was picked. */
  const measures = useMemo(
    () =>
      vault.measurements.map((m) =>
        m.photo && photoPicked.includes(m.name) ? m.photo : m,
      ),
    [vault, photoPicked],
  );
  const pickPhoto = useCallback((name: string, photo: boolean) => {
    setPhotoPicked((names) => [
      ...names.filter((n) => n !== name),
      ...(photo ? [name] : []),
    ]);
  }, []);

  /** Step-1 freshness warning (>90d — warn, never block): nothing in the set is newer. */
  const staleWarning =
    measures.length > 0 &&
    measures.every(
      (m) => m.measured_at && freshnessOf(m.measured_at) === "stale",
    );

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
      ? measures.length > 0 && look.takesRequests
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
    if (!post || submitting) return;
    setSubmitting(true);
    setFailure(null);
    setAddressErrors({});
    try {
      const order = await ordersRepo.create(
        post.id,
        {
          ...(photoPicked.length > 0 ? { photo_measures: photoPicked } : {}),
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
          // The vault emptied between steps: back to the list, read again.
          setStep(0);
          setPhotoPicked([]);
          reloadMeasures();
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
  }, [
    post,
    photoPicked,
    details,
    idempotencyKey,
    submitting,
    choice,
    reloadMeasures,
  ]);

  return {
    step,
    offered: vault.measurements,
    missing: vault.missing,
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
