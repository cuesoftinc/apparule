"use client";

// The carrier's story of one parcel (R48): newest step current, earlier steps
// done, and the tracking number above. Shown in the order thread and in the
// order detail once a label exists.
import { ExternalLink, Truck } from "@/components/icons";
import type { Shipment } from "@/models";
import { OrderTimelineRow } from "@/components/ui/OrderTimelineRow";
import { Bone } from "@/components/ui/Skeleton";
import { tNow, N_ } from "@/i18n/marker";

const STATUS_LABEL: Record<string, string> = {
  label_created: N_("Label created"),
  in_transit: N_("In transit"),
  out_for_delivery: N_("Out for delivery"),
  delivered: N_("Delivered"),
  exception: N_("Delivery problem"),
  returned: N_("Returning to the designer"),
};

export function statusLabel(status: string): string {
  return STATUS_LABEL[status] ?? status;
}

export function TrackingTimeline({
  shipment,
  className,
}: {
  shipment: Shipment;
  className?: string;
}) {
  if (!shipment.tracking_number) return null;
  const events = [...shipment.events].reverse();
  const done = shipment.status === "delivered";
  return (
    <section
      aria-label={tNow("Tracking")}
      data-testid="tracking-timeline"
      className={className}
    >
      <p className="flex items-center gap-2 px-page pb-2 text-caption text-text-2 md:px-0">
        <Truck aria-hidden="true" className="size-4" />
        <span>
          {shipment.carrier ? `${shipment.carrier} · ` : ""}
          <span className="tnum text-text">{shipment.tracking_number}</span>
        </span>
      </p>
      {shipment.tracking_url ? (
        <p className="px-page pb-2 md:px-0">
          <a
            href={shipment.tracking_url}
            target="_blank"
            rel="noopener noreferrer"
            data-testid="tracking-carrier-link"
            className="inline-flex cursor-pointer items-center gap-1 text-caption font-semibold text-link underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
          >
            {tNow("Track on Carrier Site")}
            <ExternalLink aria-hidden="true" className="size-3.5" />
          </a>
        </p>
      ) : null}
      <ol className="px-page md:px-0" aria-label={tNow("Tracking events")}>
        {events.map((event, i) => (
          <li key={event.key}>
            <OrderTimelineRow
              dot={i === 0 && !done ? "current" : "done"}
              connector="drawn"
              label={`${statusLabel(event.status)}${event.location ? ` · ${event.location}` : ""}`}
              timestamp={event.occurred_at}
            />
          </li>
        ))}
        <li>
          <OrderTimelineRow
            dot={events.length === 0 ? "current" : "done"}
            connector="none"
            label={tNow("Label created")}
            timestamp={undefined}
          />
        </li>
      </ol>
    </section>
  );
}

/** Loading layout of TrackingTimeline: the tracking line and four rows. */
export function TrackingTimelineSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={tNow("Loading")}
      data-testid="tracking-skeleton"
      className="flex flex-col gap-3 px-page md:px-0"
    >
      <Bone className="h-4 w-48 rounded-pill" />
      {Array.from({ length: 4 }, (_, i) => (
        <div key={i} className="flex gap-3">
          <Bone className="mt-1 size-3 shrink-0 rounded-pill" />
          <div className="flex flex-1 flex-col gap-1">
            <Bone className="h-4 w-[55%] rounded-pill" />
            <Bone className="h-3 w-24 rounded-pill" />
          </div>
        </div>
      ))}
    </div>
  );
}
