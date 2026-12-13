"use client";

// Orders and Samples (R122): what the account asked a designer for as a
// buyer, and what buyers asked of it as a designer, with each one's state.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState, type ReactNode } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { Chip } from "@/components/ui/Chip";
import { RowsSkeleton } from "@/components/dashboard/settings/PaneParts";
import {
  useSampleRequests,
  useWholesaleOrders,
} from "@/controllers/use-wholesale-orders";
import { formatAgoPhrase, formatMoney } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import type { SampleRequest, WholesaleOrder } from "@/models/entities/trade";
import { StatePill, WHOLESALE_PATH } from "./wholesale-parts";
import { ErrorState } from "@/components/ui/ErrorState";

type Tab = "orders" | "samples";
const TABS: { key: Tab; label: string }[] = [
  { key: "orders", label: N_("Orders") },
  { key: "samples", label: N_("Samples") },
];

const ROW =
  "flex items-center gap-3 border-b border-border px-4 py-3 text-start transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none focus-visible:outline-2 focus-visible:outline-offset-[-2px] focus-visible:outline-accent-start";

function OrderRow({ order }: { order: WholesaleOrder }) {
  const t = useT();
  const other =
    order.as === "buyer" ? order.designer.display_name : order.store_name;
  return (
    <li>
      <Link
        href={`${WHOLESALE_PATH}/orders/${encodeURIComponent(order.id)}`}
        data-testid="wholesale-order-row"
        className={`${ROW} cursor-pointer`}
      >
        <span className="flex min-w-0 flex-1 flex-col">
          <span className="truncate text-body font-semibold text-text">
            {other}
          </span>
          <span className="truncate text-caption text-text-2">
            {t("{units, plural, one{{units} piece} other{{units} pieces}}", {
              units: order.total_units,
            })}
            {" · "}
            {formatMoney(order.total_minor, order.currency)}
            {" · "}
            {formatAgoPhrase(order.created_at)}
          </span>
        </span>
        <StatePill state={order.state} />
      </Link>
    </li>
  );
}

function SampleRow({ sample }: { sample: SampleRequest }) {
  const other =
    sample.as === "buyer" ? sample.designer.display_name : sample.store_name;
  return (
    <li>
      <Link
        href={`${WHOLESALE_PATH}/samples/${encodeURIComponent(sample.id)}`}
        data-testid="wholesale-sample-row"
        className={`${ROW} cursor-pointer`}
      >
        <span className="flex min-w-0 flex-1 flex-col">
          <span className="truncate text-body font-semibold text-text">
            {other}
          </span>
          <span className="truncate text-caption text-text-2">
            {sample.caption} · {sample.size_label} ·{" "}
            {formatAgoPhrase(sample.created_at)}
          </span>
        </span>
        <StatePill state={sample.state} />
      </Link>
    </li>
  );
}

function List<T extends { id: string }>({
  list,
  empty,
  label,
  row,
}: {
  list:
    | ReturnType<typeof useWholesaleOrders>
    | ReturnType<typeof useSampleRequests>;
  empty: string;
  label: string;
  row: (item: T) => ReactNode;
}) {
  const t = useT();
  if (list.status === "loading") return <RowsSkeleton sections={[3]} />;
  if (list.status === "error") {
    return (
      <ErrorState
        fill
        title={t("pressLoadFailedTitle")}
        onRetry={list.reload}
      />
    );
  }
  const items = list.items as unknown as T[];
  return items.length === 0 ? (
    <p role="status" className="px-4 pt-2 text-body text-text-2">
      {empty}
    </p>
  ) : (
    <>
      <ul aria-label={label}>{items.map(row)}</ul>
      <PagedFooter
        hasMore={list.hasMore}
        loading={list.loadingMore}
        failed={list.moreFailed}
        onLoadMore={() => void list.more()}
        count={items.length}
        skeleton={<RowsSkeleton sections={[2]} head={false} />}
        testId="wholesale-footer"
      />
    </>
  );
}

export function WholesaleDeskScreen() {
  const t = useT();
  const router = useRouter();
  const [tab, setTab] = useState<Tab>("orders");
  const orders = useWholesaleOrders();
  const samples = useSampleRequests();
  return (
    <section
      aria-label={t("Orders and Samples")}
      className="mx-auto flex min-w-0 max-w-[640px] flex-1 flex-col"
      data-testid="wholesale-desk"
    >
      <PageHeader
        title={t("Orders and Samples")}
        back={{ onBack: () => router.back() }}
      />
      <div className="flex flex-wrap gap-2 px-4 pb-3 pt-1">
        {TABS.map((item) => (
          <Chip
            key={item.key}
            kind={tab === item.key ? "selected" : "default"}
            label={t(item.label)}
            aria-pressed={tab === item.key}
            onClick={() => setTab(item.key)}
          />
        ))}
      </div>
      {tab === "orders" ? (
        <List<WholesaleOrder>
          list={orders}
          empty={t("No orders yet")}
          label={t("Orders")}
          row={(order) => <OrderRow key={order.id} order={order} />}
        />
      ) : (
        <List<SampleRequest>
          list={samples}
          empty={t("No sample requests yet")}
          label={t("Samples")}
          row={(sample) => <SampleRow key={sample.id} sample={sample} />}
        />
      )}
    </section>
  );
}
