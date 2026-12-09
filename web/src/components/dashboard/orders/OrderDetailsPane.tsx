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
  FileText,
  Landmark,
  MapPin,
  Package,
  Palette,
  Ruler,
  Shirt,
  StickyNote,
  Truck,
} from "lucide-react";
import { useOrder } from "@/controllers/use-orders";
import { formatCm, formatMoney } from "@/lib/format";
import { humanizeMeasureName } from "@/components/ui/ManualMeasureRow";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { DECLINE_REASONS, DISPUTE_REASONS } from "./OrderDialogs";
import { useViewerRole } from "./order-pane-data";
import { CustomsDialog, ParcelDialog } from "./ShippingEditDialogs";
import { TrackingTimeline } from "./TrackingTimeline";
import {
  OrderPane,
  OrderPaneError,
  OrderPaneLoading,
  OrderPaneNoAccess,
  PaneSection,
} from "./OrderPane";

const SHOWN = 4;

const GARMENT_LABEL: Record<string, string> = {
  dress: "Dress",
  agbada: "Agbada or boubou",
  kaftan: "Kaftan",
  suit: "Suit",
  skirt: "Skirt",
  shirt: "Shirt",
};

export function OrderDetailsPane({ orderId }: { orderId: string }) {
  const router = useRouter();
  const detail = useOrder(orderId);
  const order = detail.order;
  const [all, setAll] = useState(false);
  const { role } = useViewerRole(order);
  const [editing, setEditing] = useState<null | "parcel" | "customs">(null);

  const toOrder = () => router.push(`/dashboard/orders/${orderId}`);
  if (detail.loading) {
    return (
      <OrderPaneLoading onBack={toOrder} drillIn backLabel="Back to order" />
    );
  }
  if (detail.noAccess) {
    return (
      <OrderPaneNoAccess
        title="Order"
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
        backLabel="Back to order"
      />
    );
  }

  // The designer corrects the parcel and the customs lines until the label is on its way.
  const canEdit =
    role === "designer" &&
    ["quoted", "selected", "label_created"].includes(
      order.shipping?.status ?? "",
    ) &&
    ["requested", "quoted", "paid", "in_progress"].includes(order.status);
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
      title={`Order ${order.order_number}`}
      onBack={toOrder}
      backLabel="Back to order"
      drillIn
      testId="order-details"
    >
      {/* rows bleed their 16 px inset, so their icons sit on the edge */}
      <div className="flex flex-col md:-mx-4">
        <PaneSection bled>Measurements</PaneSection>
        {measurements.length === 0 ? (
          <SettingsRow
            icon={Ruler}
            title="No measurements"
            subtitle="This order’s measurement snapshot was deleted."
            testId="snapshot-row"
          />
        ) : (
          <>
            <SettingsRow
              icon={Ruler}
              title={`Snapshot · ${measurements.length} values`}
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
            <PaneSection bled>Request</PaneSection>
            {order.fabric ? (
              <SettingsRow
                icon={Shirt}
                title="Fabric"
                subtitle={order.fabric}
              />
            ) : null}
            {order.colour ? (
              <SettingsRow
                icon={Palette}
                title="Colour"
                subtitle={order.colour}
              />
            ) : null}
            {order.target_date ? (
              <SettingsRow
                icon={CalendarDays}
                title="Needed by"
                subtitle={format(new Date(order.target_date), "MMM d, yyyy")}
              />
            ) : null}
          </>
        ) : null}
        <PaneSection bled>Delivery</PaneSection>
        <SettingsRow
          icon={MapPin}
          title={order.delivery.recipient_name}
          subtitle={address}
        />
        {order.notes ? (
          <>
            <PaneSection bled>Notes</PaneSection>
            <SettingsRow
              icon={StickyNote}
              title="Notes"
              subtitle={order.notes}
            />
          </>
        ) : null}
        {order.shipping ? (
          <>
            <PaneSection bled>Shipping</PaneSection>
            <SettingsRow
              icon={Package}
              title={`${GARMENT_LABEL[order.shipping.parcel.garment_type] ?? order.shipping.parcel.garment_type} · ${(order.shipping.parcel.weight_g / 1000).toFixed(1)} kg`}
              subtitle={`${order.shipping.parcel.length_cm} × ${order.shipping.parcel.width_cm} × ${order.shipping.parcel.height_cm} cm${canEdit ? " · tap to edit" : " (estimate)"}`}
              chevron={canEdit}
              onClick={canEdit ? () => setEditing("parcel") : undefined}
              testId="parcel-row"
            />
            {order.shipping.international
              ? order.shipping.customs.map((item) => (
                  <SettingsRow
                    key={`${item.hs_code}-${item.description}`}
                    icon={FileText}
                    title={`${item.description} · HS ${item.hs_code}`}
                    subtitle={`Declared ${formatMoney(item.declared_cents, order.currency)} · made in ${item.origin_country}`}
                    chevron={canEdit}
                    onClick={canEdit ? () => setEditing("customs") : undefined}
                    testId="customs-row"
                  />
                ))
              : null}
            {order.shipping.duties_note ? (
              <SettingsRow
                icon={Landmark}
                title={
                  order.shipping.duties_payer === "included"
                    ? "Duties and taxes included"
                    : "Duties and taxes paid on delivery"
                }
                subtitle={order.shipping.duties_note}
                testId="duties-row"
              />
            ) : null}
          </>
        ) : null}
        {order.tracking ? (
          <>
            <PaneSection bled>Tracking</PaneSection>
            <SettingsRow
              icon={Truck}
              title="Tracking number"
              subtitle={order.tracking}
            />
            {order.shipping?.tracking_number ? (
              <div className="md:px-4">
                <TrackingTimeline shipment={order.shipping} />
              </div>
            ) : null}
          </>
        ) : null}
        {declineLabel ? (
          <>
            <PaneSection bled>Declined</PaneSection>
            <SettingsRow icon={Ban} title={declineLabel} />
          </>
        ) : null}
        {dispute ? (
          <>
            <PaneSection bled>Dispute</PaneSection>
            <SettingsRow
              icon={AlertCircle}
              title="Dispute"
              subtitle={dispute}
            />
          </>
        ) : null}
      </div>
      {editing === "parcel" && order.shipping ? (
        <ParcelDialog
          open
          onOpenChange={(open) => setEditing(open ? "parcel" : null)}
          parcel={order.shipping.parcel}
          onSubmit={detail.setShippingParcel}
        />
      ) : null}
      {editing === "customs" && order.shipping ? (
        <CustomsDialog
          open
          onOpenChange={(open) => setEditing(open ? "customs" : null)}
          items={order.shipping.customs}
          currency={order.currency}
          onSubmit={detail.setShippingCustoms}
        />
      ) : null}
    </OrderPane>
  );
}
