"use client";

// Orders frame (Figma Web 06) on the desktop page scaffold: from 744 the
// page title "Orders" sits left with no back arrow (the rail opens it), the
// role tabs and filter chips run along the content edge under it, and the
// list fills the content column; from 880 the open order sits beside the
// list in a pane (its card marked in the list) and both scroll inside the
// viewport-tall page. Loading mirrors that layout; empty and error centre
// in the space left. Under 744
// the phone layout stands: the list at the index (back goes to the profile)
// and each pane alone on its own route.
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
import { ErrorState } from "@/components/ui/ErrorState";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { RequestCard } from "@/components/ui/RequestCard";
import {
  AppPage,
  PageHeader,
  PageState,
  PageToolbar,
} from "@/components/dashboard/page-scaffold";
import { moneyOptionsFor } from "@/lib/format";
import { PausedBanner } from "../safety/PausedBanner";
import { OrderPaneLoading } from "./OrderPane";
import { OrdersListSkeleton } from "./OrdersSkeletons";
import {
  FILTERS,
  matchesFilter,
  type OrdersFilter,
  type OrdersRole,
} from "./orders-copy";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { TabList } from "@/components/ui/TabList";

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
  { key: "customer", label: N_("As Customer") },
  { key: "designer", label: N_("As Designer") },
] as const;

/** The list column: one card per order (under the scaffold's toolbar). */
function OrdersList({
  role,
  all,
  visible,
  selectedId,
}: {
  role: OrdersRole;
  all: CommissionRequest[];
  visible: CommissionRequest[];
  /** The order open in the pane beside the list. */
  selectedId: string | null;
}) {
  const t = useT();
  const money = moneyOptionsFor(all.map((o) => o.currency));
  if (visible.length === 0) {
    return (
      // From 880 the filter's empty line is the page's: centred across the
      // whole content area (the pane beside it is empty), as Ads does it.
      <p className="px-page py-12 text-center text-body text-text-2 md:px-0 min-[880px]:pointer-events-none min-[880px]:absolute min-[880px]:inset-0 min-[880px]:flex min-[880px]:items-center min-[880px]:justify-center min-[880px]:py-0">
        {t("Nothing here yet.")}
      </p>
    );
  }
  return (
    <ul data-testid="orders-list" className="flex flex-col md:gap-2">
      {visible.map((order) => (
        <li key={order.id} className="px-page py-2 md:px-0 md:py-0">
          <RequestCard
            order={order}
            role={role}
            href={`/dashboard/orders/${order.id}`}
            selected={order.id === selectedId}
            {...money}
          />
        </li>
      ))}
    </ul>
  );
}

function FrameBody({ children }: { children: ReactNode }) {
  const t = useT();
  const pathname = usePathname();
  const router = useRouter();
  const { account } = useAuth();
  const designerEnabled = account?.designer.enabled ?? false;
  const [pickedRole, setRole] = useState<OrdersRole | null>(null);
  const [filter, setFilter] = useState<OrdersFilter>("all");
  // A designer lands on the requests that come to them; with none waiting, on their own orders.
  const role: OrdersRole = designerEnabled
    ? (pickedRole ?? "designer")
    : "customer";
  const { orders, loading, error, reload, more } = useOrders(role);
  if (
    designerEnabled &&
    pickedRole === null &&
    !loading &&
    !error &&
    orders.length === 0
  ) {
    setRole("customer");
  }
  const visible = useMemo(
    () => orders.filter((o) => matchesFilter(o.status, filter)),
    [orders, filter],
  );
  const index = pathname === "/dashboard/orders";
  const openId = index
    ? (visible[0]?.id ?? orders[0]?.id ?? null)
    : (pathname.split("/")[3] ?? null);
  // Nothing to list: the state takes the whole body, no pane beside it.
  const listless = index && !loading && (Boolean(error) || orders.length === 0);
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
  const toProfile = () =>
    router.push(account ? `/dashboard/${account.username}` : "/dashboard");
  // The role tabs and filter chips: under the title while there is nothing
  // to list; otherwise at the top of the list column, so from 880 the open
  // order's pane title sits level with the list, as Ads and Settings do,
  // whatever the toolbar holds.
  const toolbar = (
    <PageToolbar className={clsx(!listless && "min-[880px]:mt-0")}>
      <div className="flex w-full flex-col md:gap-3">
        {designerEnabled ? (
          <TabList
            tabs={ROLE_TABS}
            value={role}
            onChange={setRole}
            label={t("Orders")}
            layout="fill"
            indicator="underline"
          />
        ) : null}
        <div
          role="group"
          aria-label={t("Filter orders")}
          className="flex gap-2 px-page py-4 md:p-0"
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
      </div>
    </PageToolbar>
  );

  return (
    <FrameContext.Provider value={value}>
      <AppPage fill={!listless}>
        {/* On an order's own route under 880 the pane is the page. */}
        <div
          className={clsx(
            "flex shrink-0 flex-col",
            !index && "hidden min-[880px]:flex",
          )}
        >
          <PageHeader
            title={t("Orders")}
            back={{
              hideFrom: "md",
              label: N_("Back to profile"),
              onBack: toProfile,
            }}
          />
          <PausedBanner className="mx-4 mb-2 md:mx-0" />
          {listless ? toolbar : null}
        </div>
        {listless ? (
          <PageState>
            {error ? (
              <ErrorState
                title={t("Couldn't load your orders")}
                onRetry={() => void reload()}
              />
            ) : (
              <EmptyState
                context="orders"
                title={
                  role === "designer"
                    ? t("No requests yet")
                    : t("No orders yet")
                }
                line={
                  role === "designer"
                    ? t("Publish outfits and customers can request them.")
                    : t(
                        "Request an outfit from a designer to start your first order.",
                      )
                }
                ctaLabel={
                  role === "designer"
                    ? t("Create a Post")
                    : t("Browse Designers")
                }
                onCta={() =>
                  router.push(
                    role === "designer"
                      ? "/dashboard/create"
                      : "/dashboard/explore",
                  )
                }
                tonal
              />
            )}
          </PageState>
        ) : (
          <div
            data-testid="orders-frame"
            className="relative flex min-h-0 w-full flex-1 pb-28 md:pb-0 min-[880px]:mt-6 min-[880px]:gap-8"
          >
            <section
              aria-label={t("Orders")}
              data-testid="orders-list-pane"
              className={clsx(
                // The cards' own 16 px inset bleeds past the content edge,
                // so their pictures line up with the title and the chips.
                "w-full shrink-0 md:-mx-4 md:w-[calc(100%+2rem)] min-[880px]:mx-0 min-[880px]:-ms-4 min-[880px]:mt-0 min-[880px]:block min-[880px]:w-[320px] min-[880px]:overflow-y-auto lg:w-[360px] xl:w-[400px]",
                index ? "block" : "hidden",
              )}
            >
              <div className="md:px-page">{toolbar}</div>
              <div className="md:mt-6">
                {loading ? (
                  <OrdersListSkeleton />
                ) : (
                  <>
                    <OrdersList
                      role={role}
                      all={orders}
                      visible={visible}
                      selectedId={openId}
                    />
                    <PagedFooter
                      hasMore={more.hasMore}
                      loading={more.loadingMore}
                      failed={more.loadMoreFailed}
                      onLoadMore={more.loadMore}
                      count={orders.length}
                      skeleton={<OrdersListSkeleton />}
                      testId="orders-footer"
                    />
                  </>
                )}
              </div>
            </section>
            <div
              data-testid="orders-pane-slot"
              className={clsx(
                // The pane insets its content 16 px, so its box bleeds that
                // far past the page edge it touches: under 880 both edges,
                // from 880 the right one (the list bleeds the left).
                "min-w-0 flex-1 md:-mx-4 min-[880px]:ms-0 min-[880px]:-me-4",
                !index
                  ? "flex"
                  : !loading && visible.length === 0
                    ? "hidden"
                    : "hidden min-[880px]:flex",
              )}
            >
              {index && loading ? (
                <OrderPaneLoading onBack={() => undefined} />
              ) : (
                children
              )}
            </div>
          </div>
        )}
      </AppPage>
    </FrameContext.Provider>
  );
}

export function OrdersFrame({ children }: { children: ReactNode }) {
  return <FrameBody>{children}</FrameBody>;
}
