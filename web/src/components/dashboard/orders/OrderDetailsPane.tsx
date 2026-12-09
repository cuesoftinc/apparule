"use client";

// Order details (Figma Web 06 · Order Detail · Details): the measurement
// snapshot the designer was sent (frozen at the request), or its empty row
// once the copy is erased, the delivery address and the notes; tracking, the
// decline reason and the dispute show when the order has them.
import { useState } from "react";
import { useRouter } from "next/navigation";
import { format } from "date-fns";
import {
  AlertCircle,
  Ban,
  CalendarDays,
  MapPin,
  Palette,
  Ruler,
  Shirt,
  StickyNote,
  Truck,
} from "lucide-react";
import { useOrder } from "@/controllers/use-orders";
import { formatCm } from "@/lib/format";
import { humanizeMeasureName } from "@/components/ui/ManualMeasureRow";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { DECLINE_REASONS, DISPUTE_REASONS } from "./OrderDialogs";
import {
  OrderPane,
  OrderPaneError,
  OrderPaneLoading,
  OrderPaneNoAccess,
  PaneSection,
} from "./OrderPane";
import { useT } from "@/i18n/I18nProvider";

const SHOWN = 4;

export function OrderDetailsPane({ orderId }: { orderId: string }) {
  const t = useT();
  const router = useRouter();
  const detail = useOrder(orderId);
  const order = detail.order;
  const [all, setAll] = useState(false);

  const toOrder = () => router.push(`/dashboard/orders/${orderId}`);
  if (detail.loading) {
    return (
      <OrderPaneLoading
        onBack={toOrder}
        drillIn
        backLabel={t("Back to order")}
      />
    );
  }
  if (detail.noAccess) {
    return (
      <OrderPaneNoAccess
        title={t("Order")}
        onBack={() => router.push("/dashboard/orders")}
      />
    );
  }
  if (detail.error || !order) {
    return (
      <OrderPaneError
        onBack={toOrder}
        onRetry={() => void detail.reload()}
        drillIn
        backLabel={t("Back to order")}
      />
    );
  }

  const { measurements, measured_at, method } = order.snapshot.values;
  const shown = all ? measurements : measurements.slice(0, SHOWN);
  const measuredOn = [
    measured_at ? format(new Date(measured_at), "MMM d, yyyy") : "",
    method ?? "",
  ]
    .filter(Boolean)
    .join(" · ");
  const address = [order.delivery.line1, order.delivery.city]
    .filter(Boolean)
    .join(", ");
  const declineLabel = order.decline_reason
    ? (DECLINE_REASONS.find((r) => r.value === order.decline_reason)?.label ??
      order.decline_reason)
    : null;
  const dispute = order.dispute
    ? [
        DISPUTE_REASONS.find((r) => r.value === order.dispute?.reason)?.label ??
          order.dispute.reason,
        order.dispute.detail,
      ]
        .filter(Boolean)
        .join(" · ")
    : null;

  return (
    <OrderPane
      title={t("Order {orderNumber}", { orderNumber: order.order_number })}
      onBack={toOrder}
      backLabel={t("Back to order")}
      drillIn
      testId="order-details"
    >
      {/* rows bleed their 16 px inset, so their icons sit on the edge */}
      <div className="flex flex-col md:-mx-4">
        <PaneSection bled>{t("Measurements")}</PaneSection>
        {measurements.length === 0 ? (
          <SettingsRow
            icon={Ruler}
            title={t("No measurements")}
            subtitle={t("This order’s measurement snapshot was deleted.")}
            testId="snapshot-row"
          />
        ) : (
          <>
            <SettingsRow
              icon={Ruler}
              title={t("Snapshot · {count} values", {
                count: measurements.length,
              })}
              subtitle={measuredOn}
              chevron={measurements.length > SHOWN}
              onClick={
                measurements.length > SHOWN
                  ? () => setAll((v) => !v)
                  : undefined
              }
              testId="snapshot-row"
            />
            <ul data-testid="snapshot-values">
              {shown.map((m) => (
                <li key={m.name}>
                  <SettingsRow
                    icon={Ruler}
                    title={humanizeMeasureName(m.name)}
                    subtitle={`${formatCm(m.value_cm)} · ${formatCm(m.value_cm, "cm")}`}
                  />
                </li>
              ))}
            </ul>
          </>
        )}
        {order.fabric || order.colour || order.target_date ? (
          <>
            <PaneSection bled>{t("Request")}</PaneSection>
            {order.fabric ? (
              <SettingsRow
                icon={Shirt}
                title={t("Fabric")}
                subtitle={order.fabric}
              />
            ) : null}
            {order.colour ? (
              <SettingsRow
                icon={Palette}
                title={t("Colour")}
                subtitle={order.colour}
              />
            ) : null}
            {order.target_date ? (
              <SettingsRow
                icon={CalendarDays}
                title={t("Needed by")}
                subtitle={format(new Date(order.target_date), "MMM d, yyyy")}
              />
            ) : null}
          </>
        ) : null}
        <PaneSection bled>{t("Delivery")}</PaneSection>
        <SettingsRow
          icon={MapPin}
          title={order.delivery.recipient_name}
          subtitle={address}
        />
        {order.notes ? (
          <>
            <PaneSection bled>{t("Notes")}</PaneSection>
            <SettingsRow
              icon={StickyNote}
              title={t("Notes")}
              subtitle={order.notes}
            />
          </>
        ) : null}
        {order.tracking ? (
          <>
            <PaneSection bled>{t("Tracking")}</PaneSection>
            <SettingsRow
              icon={Truck}
              title={t("Tracking number")}
              subtitle={order.tracking}
            />
          </>
        ) : null}
        {declineLabel ? (
          <>
            <PaneSection bled>{t("Declined")}</PaneSection>
            <SettingsRow icon={Ban} title={declineLabel} />
          </>
        ) : null}
        {dispute ? (
          <>
            <PaneSection bled>{t("Dispute")}</PaneSection>
            <SettingsRow
              icon={AlertCircle}
              title={t("Dispute")}
              subtitle={dispute}
            />
          </>
        ) : null}
      </div>
    </OrderPane>
  );
}
