"use client";

// Bookings inbox (R24): a model answers requests (Accept, Decline); a
// designer or organiser sees what they asked and can Cancel. A date clash on
// Accept reads as the date_taken message. Skeleton rows mirror the loaded rows.
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { CalendarCheck } from "@/components/icons";
import { labelYmd } from "@/components/ads/calendar-days";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
  PageToolbar,
} from "@/components/dashboard/page-scaffold";
import { Avatar } from "@/components/ui/Avatar";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { Chip } from "@/components/ui/Chip";
import { useBookings } from "@/controllers/use-bookings";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { useRoles } from "@/controllers/use-roles";
import { formatMoney } from "@/lib/format";
import type { BookingSide, ModelBooking } from "@/models/entities/modelling";
import { BookingStatePill, modelHref } from "./model-parts";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

export function bookingDates(b: Pick<ModelBooking, "starts_on" | "ends_on">) {
  return b.starts_on === b.ends_on
    ? labelYmd(b.starts_on)
    : tNow("{from} to {to}", {
        from: labelYmd(b.starts_on),
        to: labelYmd(b.ends_on),
      });
}

function BookingRow({
  booking,
  side,
  busy,
  onAccept,
  onDecline,
  onCancel,
}: {
  booking: ModelBooking;
  side: BookingSide;
  busy: boolean;
  onAccept: () => void;
  onDecline: () => void;
  onCancel: () => void;
}) {
  const t = useT();
  const other = side === "model" ? booking.requester : booking.model;
  const href =
    side === "model"
      ? `/dashboard/${other.username}`
      : modelHref(other.username);
  const lines = [
    bookingDates(booking),
    booking.event ? booking.event.title : null,
    booking.rate_offer_minor !== null && booking.currency
      ? `Offer ${formatMoney(booking.rate_offer_minor, booking.currency)}`
      : null,
  ].filter(Boolean);
  const answerable = side === "model" && booking.state === "pending";
  const cancellable =
    !answerable &&
    (booking.state === "pending" || booking.state === "accepted");
  return (
    <li
      data-testid="booking-row"
      data-state={booking.state}
      className="flex flex-col gap-3 border-b border-border py-4"
    >
      <div className="flex items-start gap-3">
        <Link
          href={href}
          className="cursor-pointer rounded-pill focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
          aria-label={other.display_name}
        >
          <Avatar size={44} src={other.avatar_url} name={other.display_name} />
        </Link>
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <Link
            href={href}
            className="cursor-pointer truncate font-display text-body font-bold text-text hover:underline"
          >
            {other.display_name}
          </Link>
          {lines.map((line) => (
            <span
              key={String(line)}
              className="truncate text-caption text-text-2"
            >
              {line}
            </span>
          ))}
          {booking.note ? (
            <p className="mt-1 text-body text-text">{booking.note}</p>
          ) : null}
        </div>
        <BookingStatePill state={booking.state} />
      </div>
      {answerable ? (
        <div className="flex gap-2 md:ps-14">
          <Button size="sm" loading={busy} onClick={onAccept}>
            {t("Accept")}
          </Button>
          <Button
            size="sm"
            kind="secondary"
            disabled={busy}
            onClick={onDecline}
          >
            {t("Decline")}
          </Button>
        </div>
      ) : cancellable ? (
        <div className="flex gap-2 md:ps-14">
          <Button
            size="sm"
            kind="quietDanger"
            loading={busy}
            onClick={onCancel}
          >
            {t("Cancel Booking")}
          </Button>
        </div>
      ) : null}
    </li>
  );
}

/** Loading rows: avatar, three lines and the state pill, as the loaded row draws them. */
export function BookingRowsSkeleton({ rows = 4 }: { rows?: number }) {
  return (
    <ul aria-hidden data-testid="bookings-skeleton">
      {Array.from({ length: rows }, (_, i) => (
        <li
          key={i}
          data-testid="booking-row-skeleton"
          className="flex items-start gap-3 border-b border-border py-4"
        >
          <SkeletonBlock className="size-11 shrink-0 rounded-pill" />
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <SkeletonBlock className="h-3.5 w-40 rounded-pill" />
            <SkeletonBlock className="h-2.5 w-56 max-w-full rounded-pill" />
          </div>
          <SkeletonBlock className="h-6 w-20 rounded-pill" />
        </li>
      ))}
    </ul>
  );
}

export function BookingsScreen() {
  const t = useT();
  const router = useRouter();
  const { isModel } = useRoles();
  const [picked, setPicked] = useState<BookingSide | null>(null);
  const side: BookingSide = picked ?? (isModel ? "model" : "requester");
  const bookings = useBookings(side);
  const { state } = bookings;

  return (
    <AppPage>
      <PageHeader
        title={t("Bookings")}
        back={{
          label: N_("Back to Models"),
          onBack: () => router.push("/dashboard/models"),
        }}
      />
      <PageToolbar
        label={t("Show bookings")}
        className="px-page pt-2 md:px-0 md:pt-0"
      >
        <div className="flex gap-2">
          <Chip
            label={t("Requested by Me")}
            kind={side === "requester" ? "selected" : "default"}
            onClick={() => setPicked("requester")}
          />
          <Chip
            label={t("Asked of Me")}
            kind={side === "model" ? "selected" : "default"}
            onClick={() => setPicked("model")}
          />
        </div>
      </PageToolbar>
      {state.status === "loading" ? (
        <PageBody className="px-page md:px-0">
          <BookingRowsSkeleton />
        </PageBody>
      ) : state.status === "ready" && state.data.length > 0 ? (
        <PageBody className="px-page md:max-w-[720px] md:px-0">
          {bookings.failure ? (
            <div data-testid="bookings-failure" className="mb-3">
              <Banner tone="warn">{bookings.failure}</Banner>
            </div>
          ) : null}
          <ul data-testid="bookings" data-state="ready">
            {state.data.map((booking) => (
              <BookingRow
                key={booking.id}
                booking={booking}
                side={side}
                busy={bookings.busyId === booking.id}
                onAccept={() => void bookings.accept(booking)}
                onDecline={() => void bookings.decline(booking)}
                onCancel={() => void bookings.cancel(booking)}
              />
            ))}
          </ul>
          <PagedFooter
            hasMore={bookings.more.hasMore}
            loading={bookings.more.loadingMore}
            failed={bookings.more.loadMoreFailed}
            onLoadMore={bookings.more.loadMore}
            count={state.data.length}
            skeleton={<BookingRowsSkeleton rows={2} />}
            testId="bookings-footer"
          />
        </PageBody>
      ) : (
        <PageState>
          <div
            data-testid="bookings"
            data-state={state.status === "ready" ? "empty" : "error"}
          >
            {state.status === "ready" ? (
              <EmptyState
                context="profile"
                icon={CalendarCheck}
                title={t("No bookings yet")}
                line={
                  side === "model"
                    ? t("Requests from designers and organisers show up here.")
                    : t("Book a model from their portfolio.")
                }
                ctaLabel={side === "model" ? undefined : t("Find Models")}
                onCta={
                  side === "model"
                    ? undefined
                    : () => router.push("/dashboard/models")
                }
              />
            ) : (
              <ErrorState
                title={t("Couldn't load bookings")}
                onRetry={bookings.reload}
                master
              />
            )}
          </div>
        </PageState>
      )}
    </AppPage>
  );
}
