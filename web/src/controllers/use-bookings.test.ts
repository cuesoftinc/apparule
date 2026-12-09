import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import { ApiError } from "@/lib/api";
import type { ModelBooking } from "@/models/entities/modelling";

const book = vi.fn();
const bookings = vi.fn();
const accept = vi.fn();
const decline = vi.fn();
const cancel = vi.fn();
vi.mock("@/models/repositories/models-repo", () => ({
  modelsRepo: {
    book: (...a: unknown[]) => book(...a),
    bookings: (...a: unknown[]) => bookings(...a),
    accept: (...a: unknown[]) => accept(...a),
    decline: (...a: unknown[]) => decline(...a),
    cancel: (...a: unknown[]) => cancel(...a),
  },
}));

import {
  DATE_TAKEN_MESSAGE,
  bookingFailureMessage,
  useBookingRequest,
  useBookings,
} from "./use-bookings";

const person = (username: string) => ({
  id: `acc-${username}`,
  username,
  display_name: username,
  avatar_url: null,
});

function row(
  id: string,
  state: ModelBooking["state"] = "pending",
): ModelBooking {
  return {
    id,
    state,
    starts_on: "2026-12-20",
    ends_on: "2026-12-20",
    note: "",
    rate_offer_minor: null,
    currency: null,
    model: person("ada.eze"),
    requester: person("amara.designs"),
    event: null,
  };
}

beforeEach(() => {
  [book, bookings, accept, decline, cancel].forEach((m) => m.mockReset());
});

describe("bookingFailureMessage", () => {
  it("names a date clash plainly", () => {
    expect(bookingFailureMessage(new ApiError("date_taken", "x", 409))).toBe(
      DATE_TAKEN_MESSAGE,
    );
    expect(bookingFailureMessage(new TypeError("offline"))).toMatch(
      /Try again/,
    );
  });
});

describe("useBookingRequest", () => {
  it("returns the booking, or the date_taken failure", async () => {
    book.mockResolvedValueOnce(row("b1"));
    const { result } = renderHook(() => useBookingRequest("ada.eze"));
    let sent: ModelBooking | null = null;
    await act(async () => {
      sent = await result.current.send({ starts_on: "2026-12-20" });
    });
    expect(sent).toMatchObject({ id: "b1" });
    expect(book).toHaveBeenCalledWith("ada.eze", { starts_on: "2026-12-20" });

    book.mockRejectedValueOnce(new ApiError("date_taken", "taken", 409));
    await act(async () => {
      sent = await result.current.send({ starts_on: "2026-12-20" });
    });
    expect(sent).toBeNull();
    expect(result.current.failure).toEqual({
      code: "date_taken",
      message: DATE_TAKEN_MESSAGE,
    });
  });
});

describe("useBookings", () => {
  it("accepts, declines and cancels in place", async () => {
    bookings.mockResolvedValue({
      items: [row("b1"), row("b2"), row("b3", "accepted")],
      next_cursor: null,
    });
    accept.mockResolvedValue(row("b1", "accepted"));
    decline.mockResolvedValue(row("b2", "declined"));
    cancel.mockResolvedValue(row("b3", "cancelled"));
    const { result } = renderHook(() => useBookings("model"));
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    await act(async () => {
      await result.current.accept(row("b1"));
      await result.current.decline(row("b2"));
      await result.current.cancel(row("b3", "accepted"));
    });
    const states =
      result.current.state.status === "ready"
        ? result.current.state.data.map((b) => b.state)
        : [];
    expect(states).toEqual(["accepted", "declined", "cancelled"]);
  });

  it("reads a clash on accept as the date_taken message and rereads", async () => {
    bookings.mockResolvedValue({ items: [row("b1")], next_cursor: null });
    accept.mockRejectedValue(new ApiError("date_taken", "taken", 409));
    const { result } = renderHook(() => useBookings("model"));
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    await act(async () => {
      await result.current.accept(row("b1"));
    });
    expect(result.current.failure).toBe(DATE_TAKEN_MESSAGE);
    await waitFor(() => expect(bookings).toHaveBeenCalledTimes(2));
  });
});
