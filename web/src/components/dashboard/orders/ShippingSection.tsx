"use client";

// Shipping at checkout (R48): live carrier rates in the order's currency,
// added to the designer's price and shown before the shopper pays, with the
// duties note. Asks for rates once when the quoted order opens; a deployment
// with no carrier answers 404 and the section steps aside.
import { Pressable } from "@/components/ui/Pressable";
import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { Check } from "@/components/icons";
import { rateTotal, type CommissionRequest } from "@/models";
import { ApiError } from "@/lib/api";
import { formatMoney } from "@/lib/format";
import { Button } from "@/components/ui/Button";
import { NoticeRow } from "@/components/ui/NoticeRow";
import { AddressDialog } from "./AddressDialog";
import { Bone } from "@/components/ui/Skeleton";
import { PaneSection } from "./OrderPane";
import { tNow } from "@/i18n/marker";

type Problem =
  | { kind: "pickup" }
  | { kind: "address"; message: string }
  | { kind: "again"; message: string };

interface Detail {
  shippingQuotes: () => Promise<CommissionRequest>;
  selectShipping: (rateId: string) => Promise<CommissionRequest>;
  updateDelivery: (
    d: CommissionRequest["delivery"],
  ) => Promise<CommissionRequest>;
}

/** Loading layout: the section title, two rate rows and the duties line. */
export function ShippingSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={tNow("Loading shipping options")}
      data-testid="shipping-skeleton"
      className="flex flex-col gap-3 px-page md:px-0"
    >
      {[0, 1].map((i) => (
        <div
          key={i}
          className="flex items-center gap-3 rounded-2xl border border-border p-4"
        >
          <Bone className="size-5 shrink-0 rounded-pill" />
          <div className="flex flex-1 flex-col gap-2">
            <Bone className="h-4 w-24 rounded-pill" />
            <Bone className="h-3 w-36 rounded-pill" />
          </div>
          <Bone className="h-4 w-16 rounded-pill" />
        </div>
      ))}
      <Bone className="h-3 w-[80%] rounded-pill" />
    </div>
  );
}

export function ShippingSection({
  order,
  detail,
  onOff,
}: {
  order: CommissionRequest;
  detail: Detail;
  /** The deployment has no carrier: pay without shipping. */
  onOff: () => void;
}) {
  const [asking, setAsking] = useState(
    !order.shipping || order.shipping.rates.length === 0,
  );
  const [problem, setProblem] = useState<Problem | null>(null);
  const [editing, setEditing] = useState(false);
  const [busyRate, setBusyRate] = useState<string | null>(null);
  const asked = useRef(false);

  const ask = () => {
    setAsking(true);
    setProblem(null);
    detail
      .shippingQuotes()
      .catch((e: unknown) => {
        const err = e as ApiError;
        if (err.status === 404 && err.code === "shipping_unavailable")
          return onOff();
        if (err.code === "ship_from_missing")
          return setProblem({ kind: "pickup" });
        if (err.code === "address_invalid") {
          const fields = (err.details?.fields ?? []) as { message: string }[];
          return setProblem({
            kind: "address",
            message: fields.length
              ? fields.map((f) => f.message).join(" · ")
              : err.message,
          });
        }
        setProblem({
          kind: "again",
          message:
            err.code === "no_rates"
              ? tNow("No carrier ships this order to your address.")
              : tNow("Shipping prices couldn’t be loaded."),
        });
      })
      .finally(() => setAsking(false));
  };

  useEffect(() => {
    if (asked.current || (order.shipping && order.shipping.rates.length > 0)) {
      return;
    }
    asked.current = true;
    ask();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const shipping = order.shipping;
  const selected = shipping?.selected ?? null;
  const goods = order.quote_cents ?? 0;

  const choose = (rateId: string) => {
    setBusyRate(rateId);
    detail.selectShipping(rateId).finally(() => setBusyRate(null));
  };

  return (
    <section aria-label={tNow("Shipping")} data-testid="shipping-section">
      <PaneSection>{tNow("Shipping")}</PaneSection>
      {asking ? <ShippingSkeleton /> : null}
      {!asking && problem?.kind === "pickup" ? (
        <NoticeRow
          icon="alert"
          title={tNow("Shipping isn’t ready yet")}
          line={tNow(
            "The designer hasn’t added a pickup address. Message them to finish setting up.",
          )}
          testId="shipping-pickup-missing"
          flush
        />
      ) : null}
      {!asking && problem?.kind === "address" ? (
        <div className="flex flex-col gap-3">
          <NoticeRow
            icon="alert"
            title={tNow("Check your delivery address")}
            line={problem.message}
            role="alert"
            testId="shipping-address-problem"
            flush
          />
          <div className="px-page md:px-0">
            <Button
              kind="secondary"
              className="self-start"
              onClick={() => setEditing(true)}
            >
              {tNow("Edit Address")}
            </Button>
          </div>
        </div>
      ) : null}
      {!asking && problem?.kind === "again" ? (
        <div className="flex flex-col gap-3 px-page md:px-0">
          <p className="text-body text-text-2">{problem.message}</p>
          <Button kind="secondary" className="self-start" onClick={ask}>
            {tNow("Try Again")}
          </Button>
        </div>
      ) : null}
      {!asking && !problem && shipping ? (
        <div className="flex flex-col gap-3 px-page md:px-0">
          <div
            role="radiogroup"
            aria-label={tNow("Shipping options")}
            className="flex flex-col gap-2"
          >
            {shipping.rates.map((rate) => {
              const on = selected?.id === rate.id;
              return (
                <Pressable
                  key={rate.id}
                  type="button"
                  role="radio"
                  aria-checked={on}
                  disabled={busyRate !== null}
                  onClick={() => choose(rate.id)}
                  data-testid={`shipping-rate-${rate.service.toLowerCase()}`}
                  className={clsx(
                    "flex cursor-pointer items-center gap-3 rounded-2xl border p-4 text-start transition-colors duration-150 hover:bg-raised focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent disabled:cursor-not-allowed motion-reduce:transition-none",
                    on ? "border-accent bg-raised" : "border-border",
                  )}
                >
                  <span
                    aria-hidden="true"
                    className={clsx(
                      "grid size-5 shrink-0 place-items-center rounded-pill border-2",
                      on
                        ? "border-accent bg-accent text-on-accent"
                        : "border-line-strong",
                    )}
                  >
                    {on ? <Check className="size-3" /> : null}
                  </span>
                  <span className="flex min-w-0 flex-1 flex-col">
                    <span className="text-body font-semibold text-text">
                      {rate.service}
                    </span>
                    <span className="text-caption text-text-2">
                      {rate.eta_max_days > 0 ? (
                        <>
                          {rate.eta_min_days === rate.eta_max_days
                            ? rate.eta_max_days
                            : `${rate.eta_min_days}–${rate.eta_max_days}`}{" "}
                          {tNow("days ·")}{" "}
                        </>
                      ) : null}
                      {rate.carrier}
                    </span>
                    <span className="text-caption text-text-2">
                      {tNow("Insured · + {money}", {
                        money: formatMoney(rate.insurance_cents, rate.currency),
                      })}
                    </span>
                  </span>
                  <span className="tnum text-body font-semibold text-text">
                    {formatMoney(rate.amount_cents, rate.currency)}
                  </span>
                </Pressable>
              );
            })}
          </div>
          {shipping.duties_note ? (
            <p className="text-caption text-text-2" data-testid="duties-note">
              {shipping.duties_note}
            </p>
          ) : null}
          {selected ? (
            <dl
              className="flex flex-col gap-1 border-t border-border pt-3 text-body"
              data-testid="shipping-total"
            >
              <div className="flex justify-between text-text-2">
                <dt>{tNow("Design")}</dt>
                <dd className="tnum">{formatMoney(goods, order.currency)}</dd>
              </div>
              <div className="flex justify-between text-text-2">
                <dt>{tNow("Shipping")}</dt>
                <dd className="tnum">
                  {formatMoney(selected.amount_cents, selected.currency)}
                </dd>
              </div>
              <div
                className="flex justify-between text-text-2"
                data-testid="shipping-insured"
              >
                <dt>
                  {tNow("Insured at")}{" "}
                  {formatMoney(selected.insured_cents, selected.currency)}
                </dt>
                <dd className="tnum">
                  {formatMoney(selected.insurance_cents, selected.currency)}
                </dd>
              </div>
              <div className="flex justify-between font-semibold text-text">
                <dt>{tNow("Total")}</dt>
                <dd className="tnum">
                  {formatMoney(goods + rateTotal(selected), order.currency)}
                </dd>
              </div>
            </dl>
          ) : (
            <p className="text-caption text-text-2">
              {tNow("Choose a shipping option to pay.")}
            </p>
          )}
        </div>
      ) : null}
      {editing ? (
        <AddressDialog
          open
          onOpenChange={setEditing}
          title={tNow("Delivery Address")}
          initial={{ ...order.delivery }}
          onSubmit={async (d) => {
            await detail.updateDelivery(d);
            setEditing(false);
            asked.current = false;
            ask();
          }}
        />
      ) : null}
    </section>
  );
}
