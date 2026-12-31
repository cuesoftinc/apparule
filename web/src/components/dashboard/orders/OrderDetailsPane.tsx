"use client";

// Order details (Figma Web 06 · Order Detail · Details): the measurement
// snapshot the designer was sent (frozen at the request), or its empty row
// once the copy is erased, the delivery address and the notes; tracking, the
// decline reason and the dispute show when the order has them.
import { useState } from "react";
import { useRouter } from "next/navigation";
import { format } from "date-fns";
import {
  CircleAlert,
  Ban,
  CalendarDays,
  CreditCard,
  FileText,
  Landmark,
  MapPin,
  Package,
  Palette,
  Ruler,
  Shirt,
  StickyNote,
  Truck,
} from "@/components/icons";
import { useOrder } from "@/controllers/use-orders";
import { formatCm, formatMoney, isSameLocalDay } from "@/lib/format";
import {
  humanizeMeasureName,
  measureLabel,
} from "@/components/ui/ManualMeasureRow";
import { methodLabel } from "@/components/ui/SessionRow";
import { regionName } from "@/models/entities/reference";
import {
  AccuracyDisclaimer,
  LessCertainDot,
  LessCertainNote,
  PhotoEstimateNote,
} from "@/components/ui/AccuracyDisclaimer";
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
  OrderPaneNotFound,
  PaneSection,
} from "./OrderPane";
import { useT } from "@/i18n/I18nProvider";
import { tNow, N_ } from "@/i18n/marker";

const GARMENT_LABEL: Record<string, string> = {
  dress: N_("Dress"),
  agbada: N_("Agbada or boubou"),
  kaftan: N_("Kaftan"),
  suit: N_("Suit"),
  skirt: N_("Skirt"),
  shirt: N_("Shirt"),
};

/** A value's own date, where it was measured on another day than the copy says. */
function ownDate(at: string | undefined, copyAt: string | undefined): string {
  if (!at || (copyAt && isSameLocalDay(at, copyAt))) return "";
  return ` · ${format(new Date(at), "MMM d, yyyy")}`;
}

export function OrderDetailsPane({ orderId }: { orderId: string }) {
  const t = useT();
  const router = useRouter();
  const detail = useOrder(orderId);
  const order = detail.order;
  const { role } = useViewerRole(order);
  const [editing, setEditing] = useState<null | "parcel" | "customs">(null);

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
  if (detail.notFound) {
    return (
      <OrderPaneNotFound
        title={t("Order")}
        onBack={() => router.push("/dashboard/orders")}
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

  // The designer corrects the parcel and the customs lines until the label is on its way.
  const canEdit =
    role === "designer" &&
    ["quoted", "selected", "label_created"].includes(
      order.shipping?.status ?? "",
    ) &&
    ["requested", "quoted", "paid", "in_progress"].includes(order.status);
  const { measurements, measured_at, method, missing, confirm_before_cut } =
    order.snapshot.values;
  // Older orders say only how the whole set was measured, not each value.
  const fromPhoto = measurements.some((m) =>
    m.source ? m.source === "pipeline" : method !== "manual",
  );
  const measuredOn = [
    measured_at ? format(new Date(measured_at), "MMM d, yyyy") : "",
    method ? t(methodLabel(method)) : "",
  ]
    .filter(Boolean)
    .join(" · ");
  const { delivery } = order;
  const address = [
    delivery.line1,
    delivery.line2,
    delivery.city,
    delivery.state,
    delivery.postal_code,
    delivery.country ? regionName(delivery.country) : "",
  ]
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
              testId="snapshot-row"
            />
            {fromPhoto ? <PhotoEstimateNote className="px-page py-2" /> : null}
            <LessCertainNote
              values={measurements}
              confirm={role === "designer" && confirm_before_cut}
              className="px-page pb-2"
            />
            <ul data-testid="snapshot-values">
              {measurements.map((m) => (
                <li key={m.name}>
                  <SettingsRow
                    icon={Ruler}
                    title={measureLabel(m)}
                    wrap={false}
                    trailing={m.less_certain ? <LessCertainDot /> : undefined}
                    subtitle={`${formatCm(m.value_cm)} · ${formatCm(m.value_cm, "cm")}${fromPhoto && m.source === "manual_correction" ? ` · ${t("Manual")}` : ""}${ownDate(m.measured_at, measured_at)}`}
                  />
                </li>
              ))}
            </ul>
            {missing?.length ? (
              <p
                data-testid="snapshot-missing"
                className="px-page py-2 text-body text-text"
              >
                {t("Not measured yet: {names}.", {
                  names: missing.map(humanizeMeasureName).join(", "),
                })}
              </p>
            ) : null}
            <AccuracyDisclaimer className="px-page py-2" />
          </>
        )}
        {order.fabric ||
        order.colour ||
        order.target_date ||
        order.budget_cents !== null ? (
          <>
            <PaneSection bled>{t("Request")}</PaneSection>
            {order.budget_cents !== null ? (
              <SettingsRow
                icon={CreditCard}
                title={t("Budget")}
                subtitle={formatMoney(order.budget_cents, order.currency)}
                testId="budget-row"
              />
            ) : null}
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
          title={delivery.recipient_name}
          subtitle={address}
          note={delivery.phone || undefined}
          wrapSubtitle
          testId="delivery-row"
        />
        {order.notes ? (
          <>
            <PaneSection bled>{t("Notes")}</PaneSection>
            <SettingsRow icon={StickyNote} title={order.notes} wrap />
          </>
        ) : null}
        {order.shipping ? (
          <>
            <PaneSection bled>{tNow("Shipping")}</PaneSection>
            <SettingsRow
              icon={Package}
              title={tNow("{garmentType} · {value} kg", {
                garmentType:
                  GARMENT_LABEL[order.shipping.parcel.garment_type] ??
                  order.shipping.parcel.garment_type,
                value: (order.shipping.parcel.weight_g / 1000).toFixed(1),
              })}
              subtitle={tNow(
                canEdit
                  ? "{length} × {width} × {height} cm · tap to edit"
                  : "{length} × {width} × {height} cm (estimate)",
                {
                  length: order.shipping.parcel.length_cm,
                  width: order.shipping.parcel.width_cm,
                  height: order.shipping.parcel.height_cm,
                },
              )}
              chevron={canEdit}
              onClick={canEdit ? () => setEditing("parcel") : undefined}
              testId="parcel-row"
            />
            {order.shipping.international
              ? order.shipping.customs.map((item) => (
                  <SettingsRow
                    key={`${item.hs_code}-${item.description}`}
                    icon={FileText}
                    title={tNow("{description} · HS {hs}", {
                      description: item.description,
                      hs: item.hs_code,
                    })}
                    subtitle={tNow("Declared {amount} · made in {country}", {
                      amount: formatMoney(item.declared_cents, order.currency),
                      country: item.origin_country,
                    })}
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
                    ? tNow("Duties and taxes included")
                    : tNow("Duties and taxes paid on delivery")
                }
                subtitle={order.shipping.duties_note}
                testId="duties-row"
              />
            ) : null}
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
            {order.shipping?.tracking_number ? (
              <div className="md:px-page">
                <TrackingTimeline shipment={order.shipping} />
              </div>
            ) : null}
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
              icon={CircleAlert}
              title={t("Dispute")}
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
