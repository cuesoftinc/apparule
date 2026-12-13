"use client";

// Booking controllers (R24): the request dialog for a model, and the
// inbox for the model (accept, decline) or the requester (cancel).
import { useCallback, useState } from "react";
import { ApiError } from "@/lib/api";
import type {
  BookingSide,
  BookingWrite,
  ModelBooking,
} from "@/models/entities/modelling";
import { modelsRepo } from "@/models/repositories/models-repo";
import { usePagedLoad } from "./use-paged-load";
import { tNow } from "@/i18n/marker";
import { N_ } from "@/i18n/marker";

export const DATE_TAKEN_MESSAGE = N_(
  "This model is already booked on those dates. Pick other dates.",
);

/** What a booking refusal reads as, in the dialog. */
export function bookingFailureMessage(error: unknown): string {
  if (error instanceof ApiError) {
    if (error.code === "date_taken") return DATE_TAKEN_MESSAGE;
    if (error.code === "booking_exists") {
      return tNow("You already asked this model for those dates.");
    }
    if (error.code === "not_bookable") {
      return tNow("This model is not taking bookings right now.");
    }
    if (error.code === "date_in_past")
      return tNow("Pick a date in the future.");
    if (error.status === 422 || error.status === 403) return error.message;
  }
  return tNow("Couldn't send your request. Try again.");
}

export interface BookingFailure {
  code: string | null;
  message: string;
}

/** Sends one booking request; a clash on dates comes back as `date_taken`. */
export function useBookingRequest(username: string) {
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<BookingFailure | null>(null);
  const send = useCallback(
    async (body: BookingWrite) => {
      setBusy(true);
      setFailure(null);
      try {
        return await modelsRepo.book(username, body);
      } catch (error) {
        setFailure({
          code: error instanceof ApiError ? error.code : null,
          message: bookingFailureMessage(error),
        });
        return null;
      } finally {
        setBusy(false);
      }
    },
    [username],
  );
  return { send, busy, failure, clear: () => setFailure(null) };
}

/** The inbox: bookings I received as a model, or ones I requested. */
export function useBookings(side: BookingSide) {
  const { state, update, reload, more } = usePagedLoad<ModelBooking>(
    (cursor) =>
      cursor
        ? modelsRepo.bookings(side, undefined, cursor)
        : modelsRepo.bookings(side),
    side,
  );
  const [busyId, setBusyId] = useState<string | null>(null);
  const [failure, setFailure] = useState<string | null>(null);

  const act = useCallback(
    async (
      booking: ModelBooking,
      call: (id: string) => Promise<ModelBooking>,
    ) => {
      setBusyId(booking.id);
      setFailure(null);
      try {
        const saved = await call(booking.id);
        update((rows) => rows.map((b) => (b.id === saved.id ? saved : b)));
      } catch (error) {
        setFailure(
          error instanceof ApiError && error.code === "date_taken"
            ? DATE_TAKEN_MESSAGE
            : "Couldn't update that booking",
        );
        reload();
      } finally {
        setBusyId(null);
      }
    },
    [update, reload],
  );

  return {
    state,
    reload,
    more,
    busyId,
    failure,
    clearFailure: () => setFailure(null),
    accept: (b: ModelBooking) => act(b, modelsRepo.accept),
    decline: (b: ModelBooking) => act(b, modelsRepo.decline),
    cancel: (b: ModelBooking) => act(b, modelsRepo.cancel),
  };
}
