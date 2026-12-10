"use client";

// Staff reporting (R48): labels whose cost differed from the shipping the
// shopper paid, with the platform's net cost per currency. Loading, empty,
// error and no-access states take the list's place.
import { useEffect, useState } from "react";
import { format } from "date-fns";
import { ApiError } from "@/lib/api";
import { formatMoney } from "@/lib/format";
import type { ShippingVarianceReport } from "@/models";
import { ordersRepo } from "@/models/repositories/orders-repo";
import { Bone } from "@/components/dashboard/orders/OrdersSkeletons";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { StatePanel } from "@/components/dashboard/safety/StatePanel";
import { tNow } from "@/i18n/marker";

type Load =
  | { kind: "loading" }
  | { kind: "ready"; report: ShippingVarianceReport }
  | { kind: "denied" }
  | { kind: "error" };

function Skeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={tNow("Loading")}
      data-testid="variance-skeleton"
      className="flex flex-col gap-3 px-4 md:px-0"
    >
      <Bone className="h-6 w-40 rounded-pill" />
      {Array.from({ length: 3 }, (_, i) => (
        <div key={i} className="flex items-center justify-between gap-3 py-2">
          <div className="flex flex-col gap-2">
            <Bone className="h-4 w-24 rounded-pill" />
            <Bone className="h-3 w-36 rounded-pill" />
          </div>
          <Bone className="h-4 w-20 rounded-pill" />
        </div>
      ))}
    </div>
  );
}

export function ShippingVarianceView() {
  const [load, setLoad] = useState<Load>({ kind: "loading" });
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let live = true;
    ordersRepo.shippingVariance().then(
      (report) => live && setLoad({ kind: "ready", report }),
      (e: unknown) =>
        live &&
        setLoad({
          kind: e instanceof ApiError && e.status === 403 ? "denied" : "error",
        }),
    );
    return () => {
      live = false;
    };
  }, [attempt]);

  return (
    <AppPage>
      <PageHeader title={tNow("Shipping Variance")} />
      <PageBody>
        {load.kind === "loading" ? <Skeleton /> : null}
        {load.kind === "denied" ? (
          <PageState>
            <StatePanel
              kind="denied"
              title={tNow("Staff only")}
              body={tNow("Shipping reporting is for Apparule staff.")}
            />
          </PageState>
        ) : null}
        {load.kind === "error" ? (
          <PageState>
            <StatePanel
              kind="error"
              title={tNow("Couldn’t load the report")}
              body={tNow("Try again in a moment.")}
              actionLabel={tNow("Try Again")}
              onAction={() => {
                setLoad({ kind: "loading" });
                setAttempt(attempt + 1);
              }}
            />
          </PageState>
        ) : null}
        {load.kind === "ready" && load.report.items.length === 0 ? (
          <PageState>
            <StatePanel
              kind="empty"
              title={tNow("No variance")}
              body={tNow(
                "Every label so far cost what the shopper paid for shipping.",
              )}
            />
          </PageState>
        ) : null}
        {load.kind === "ready" && load.report.items.length > 0 ? (
          <div className="flex flex-col gap-4 px-4 md:px-0">
            <dl className="flex flex-wrap gap-6" data-testid="variance-totals">
              {Object.entries(load.report.totals).map(([currency, cents]) => (
                <div key={currency}>
                  <dt className="text-caption text-text-2">
                    {tNow("Net cost, {currency}", { currency: currency })}
                  </dt>
                  <dd className="tnum text-title font-semibold text-text">
                    {formatMoney(cents, currency)}
                  </dd>
                </div>
              ))}
            </dl>
            <ul
              aria-label={tNow("Labels")}
              className="flex flex-col divide-y divide-border"
            >
              {load.report.items.map((item) => (
                <li
                  key={item.request_id}
                  className="flex items-center justify-between gap-4 py-3"
                  data-testid="variance-row"
                >
                  <div className="flex min-w-0 flex-col">
                    <span className="text-body font-semibold text-text">
                      {tNow("Order {orderNumber}", {
                        orderNumber: item.order_number,
                      })}
                    </span>
                    <span className="text-caption text-text-2">
                      {tNow("Paid")}{" "}
                      {formatMoney(item.paid_cents, item.currency)}{" "}
                      {tNow("· label")}{" "}
                      {formatMoney(item.label_cents, item.currency)} ·{" "}
                      {format(new Date(item.at), "MMM d, HH:mm")}
                    </span>
                  </div>
                  <span
                    className={
                      item.variance_cents > 0
                        ? "tnum text-body font-semibold text-error"
                        : "tnum text-body font-semibold text-success"
                    }
                  >
                    {item.variance_cents > 0 ? "+" : "−"}
                    {formatMoney(Math.abs(item.variance_cents), item.currency)}
                  </span>
                </li>
              ))}
            </ul>
          </div>
        ) : null}
      </PageBody>
    </AppPage>
  );
}
