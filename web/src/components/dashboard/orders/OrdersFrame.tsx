"use client";

// Orders frame (Figma Web 06): the list pane (role tabs, filter chips, order
// cards) beside the open pane at 880 px and wider; below that one column,
// the list at the index and the pane alone on its own route. While the list
// loads, fails or is empty, the list pane stands alone and centred.
import {
  createContext,
  useCallback,
  useContext,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import { usePathname, useRouter } from "next/navigation";
import clsx from "clsx";
import { useAuth } from "@/auth/AuthContext";
import { useOrders } from "@/controllers/use-orders";
import type { CommissionRequest } from "@/models";
import { Chip } from "@/components/ui/Chip";
import { EmptyState } from "@/components/ui/EmptyState";
import { FeedTabs } from "@/components/ui/FeedTabs";
import { RequestCard } from "@/components/ui/RequestCard";
import {
  PaneError,
  PaneHeader,
} from "@/components/dashboard/settings/PaneParts";
import { moneyOptionsFor } from "@/lib/format";
import { OrdersListSkeleton } from "./OrdersSkeletons";
import {
  FILTERS,
  matchesFilter,
  type OrdersFilter,
  type OrdersRole,
} from "./orders-copy";

interface OrdersFrameValue {
  role: OrdersRole;
  orders: CommissionRequest[];
  /** The first card of the list: what the index shows beside it. */
  first: CommissionRequest | null;
  loading: boolean;
  error: string | null;
  /** Show the list for the side the open order is viewed from. */
  openAs: (role: OrdersRole) => void;
}

const FrameContext = createContext<OrdersFrameValue | null>(null);

export function useOrdersFrame(): OrdersFrameValue {
  const value = useContext(FrameContext);
  if (!value) throw new Error("useOrdersFrame needs the OrdersFrame");
  return value;
}

/** The frame when there is one: panes also render alone in tests. */
export function useOptionalOrdersFrame(): OrdersFrameValue | null {
  return useContext(FrameContext);
}

const ROLE_TABS = [
  { key: "customer", label: "As Customer" },
  { key: "designer", label: "As Designer" },
] as const;

function ListPane({
  role,
  setRole,
  designerEnabled,
  filter,
  setFilter,
  all,
  visible,
  loading,
  error,
  reload,
}: {
  role: OrdersRole;
  setRole: (role: OrdersRole) => void;
  designerEnabled: boolean;
  filter: OrdersFilter;
  setFilter: (filter: OrdersFilter) => void;
  all: CommissionRequest[];
  visible: CommissionRequest[];
  loading: boolean;
  error: string | null;
  reload: () => Promise<void>;
}) {
  const router = useRouter();
  const { account } = useAuth();
  const money = moneyOptionsFor(all.map((o) => o.currency));
  return (
    <section
      aria-label="Orders"
      data-testid="orders-list-pane"
      className="flex flex-col pb-28 min-[880px]:pb-6"
    >
      <PaneHeader
        title="Orders"
        backLabel="Back to profile"
        onBack={() =>
          router.push(account ? `/dashboard/${account.username}` : "/dashboard")
        }
      />
      {designerEnabled ? (
        <FeedTabs
          tabs={ROLE_TABS}
          value={role}
          onChange={setRole}
          label="Orders"
          className="gap-6 py-1"
        />
      ) : null}
      <div
        role="group"
        aria-label="Filter orders"
        className="flex gap-2 px-4 py-[14px]"
      >
        {FILTERS.map((f) => (
          <Chip
            key={f.key}
            label={f.label}
            kind={filter === f.key ? "selected" : "default"}
            onClick={() => setFilter(f.key)}
          />
        ))}
      </div>
      {loading ? (
        <OrdersListSkeleton />
      ) : error ? (
        <PaneError
          title="Couldn't load your orders"
          onRetry={() => void reload()}
        />
      ) : all.length === 0 ? (
        <EmptyState
          context="orders"
          title={role === "designer" ? "No requests yet" : "No orders yet"}
          line={
            role === "designer"
              ? "Publish outfits and customers can request them."
              : "Request an outfit from a designer to start your first order."
          }
          ctaLabel={role === "designer" ? "Create a Post" : "Browse Designers"}
          onCta={() =>
            router.push(
              role === "designer" ? "/dashboard/create" : "/dashboard/explore",
            )
          }
          tonal
          className="py-24"
        />
      ) : visible.length === 0 ? (
        <p className="px-4 py-12 text-center text-body text-text-2">
          Nothing here yet.
        </p>
      ) : (
        <ul data-testid="orders-list" className="flex flex-col">
          {visible.map((order) => (
            <li key={order.id} className="px-4 py-2">
              <RequestCard
                order={order}
                role={role}
                href={`/dashboard/orders/${order.id}`}
                {...money}
              />
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function FrameBody({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const { account } = useAuth();
  const designerEnabled = account?.designer.enabled ?? false;
  const [pickedRole, setRole] = useState<OrdersRole>("customer");
  const [filter, setFilter] = useState<OrdersFilter>("all");
  const role: OrdersRole = designerEnabled ? pickedRole : "customer";
  const { orders, loading, error, reload } = useOrders(role);
  const visible = useMemo(
    () => orders.filter((o) => matchesFilter(o.status, filter)),
    [orders, filter],
  );
  const index = pathname === "/dashboard/orders";
  const listAlone = index && (loading || Boolean(error) || orders.length === 0);
  const openAs = useCallback(
    (next: OrdersRole) => {
      if (designerEnabled) setRole(next);
    },
    [designerEnabled],
  );
  const value = useMemo<OrdersFrameValue>(
    () => ({
      role,
      orders: visible,
      first: visible[0] ?? orders[0] ?? null,
      loading,
      error,
      openAs,
    }),
    [role, visible, orders, loading, error, openAs],
  );

  return (
    <FrameContext.Provider value={value}>
      {index ? <h1 className="sr-only min-[880px]:hidden">Orders</h1> : null}
      <div data-testid="orders-frame" className="flex min-h-screen w-full">
        <div
          className={clsx(
            "w-full shrink-0 min-[880px]:block min-[880px]:w-[400px]",
            index ? "block" : "hidden",
            listAlone && "min-[880px]:mx-auto",
          )}
        >
          <div className="min-[880px]:sticky min-[880px]:top-0 min-[880px]:max-h-screen min-[880px]:overflow-y-auto">
            <ListPane
              role={role}
              setRole={setRole}
              designerEnabled={designerEnabled}
              filter={filter}
              setFilter={setFilter}
              all={orders}
              visible={visible}
              loading={loading}
              error={error}
              reload={reload}
            />
          </div>
        </div>
        <div
          className={clsx(
            "min-w-0 flex-1",
            index ? "hidden min-[880px]:flex" : "flex",
            listAlone && "min-[880px]:hidden",
          )}
        >
          {children}
        </div>
      </div>
    </FrameContext.Provider>
  );
}

export function OrdersFrame({ children }: { children: ReactNode }) {
  return <FrameBody>{children}</FrameBody>;
}
