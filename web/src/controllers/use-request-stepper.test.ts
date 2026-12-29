// Request-stepper controller — MI-10 / flows/request.md §1: picker preload,
// step gating, delivery prefill, idempotent submit, failure taxonomy.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { Post } from "@/models";
import { ApiError } from "@/lib/api";

const measurements = vi.fn();
const listOrders = vi.fn();
const createRequest = vi.fn();
const lookOptions = vi.fn();
vi.mock("@/models/repositories/orders-repo", () => ({
  ordersRepo: {
    measurements: (...a: unknown[]) => measurements(...a),
    list: (...a: unknown[]) => listOrders(...a),
    create: (...a: unknown[]) => createRequest(...a),
    lookOptions: (...a: unknown[]) => lookOptions(...a),
  },
}));

import { useRequestStepper } from "./use-request-stepper";

const post = {
  id: "post-1",
  base_price_cents: 4_500_000,
  turnaround_days: 14,
} as Post;

const daysAgo = (days: number) =>
  new Date(Date.now() - days * 86_400_000).toISOString();
/** A typed waist with a newer photo reading beside it, and a photo knee. */
const vault = {
  measurements: [
    {
      name: "waist",
      value_cm: 84,
      source: "manual_correction",
      measured_at: daysAgo(120),
      photo: {
        name: "waist",
        value_cm: 78,
        source: "pipeline",
        measured_at: daysAgo(5),
      },
    },
    {
      name: "knee",
      value_cm: 37,
      source: "pipeline",
      measured_at: daysAgo(100),
    },
  ],
  missing: ["shoulder"],
};

const delivery = {
  recipient_name: "Kiki",
  phone: "+234",
  line1: "14 St",
  city: "Lagos",
  state: "Lagos",
  country: "NG",
};

beforeEach(() => {
  measurements.mockReset();
  listOrders.mockReset();
  createRequest.mockReset();
  lookOptions.mockReset();
  lookOptions.mockResolvedValue({
    fabrics: ["Aso Oke", "Ankara"],
    colours: ["Indigo"],
    takesRequests: true,
  });
  measurements.mockResolvedValue(vault);
  listOrders.mockResolvedValue({
    items: [{ delivery }],
    next_cursor: null,
  });
});

describe("useRequestStepper", () => {
  it("offers what the order would send and prefills delivery", async () => {
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() =>
      expect(result.current.measures.map((m) => m.value_cm)).toEqual([84, 37]),
    );
    expect(result.current.missing).toEqual(["shoulder"]);
    await waitFor(() =>
      expect(result.current.details.delivery.recipient_name).toBe("Kiki"),
    );
  });

  it("fills the form from the account when there is no earlier order", async () => {
    listOrders.mockResolvedValue({ items: [], next_cursor: null });
    const { result } = renderHook(() =>
      useRequestStepper(post, {
        recipient_name: "Kiki Adeyemi",
        city: "Lagos",
        state: "Lagos",
        country: "NG",
      }),
    );
    await waitFor(() =>
      expect(result.current.details.delivery.city).toBe("Lagos"),
    );
    expect(result.current.details.delivery.recipient_name).toBe("Kiki Adeyemi");
    // the street address and phone are still the person's to type
    expect(result.current.canContinue).toBe(true);
    act(() => result.current.next());
    expect(result.current.canContinue).toBe(false);
  });

  it("a failed read of the measurements is an error, and reading again recovers", async () => {
    measurements.mockRejectedValueOnce(new Error("offline"));
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() => expect(result.current.measuresError).toBe(true));
    expect(result.current.measuresLoading).toBe(false);
    act(() => result.current.reloadMeasures());
    await waitFor(() => expect(result.current.measures.length).toBe(2));
    expect(result.current.measuresError).toBe(false);
  });

  it("warns when nothing in the set is under 90 days old, and never blocks", async () => {
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() => expect(result.current.measures.length).toBe(2));
    expect(result.current.staleWarning).toBe(true);
    expect(result.current.canContinue).toBe(true);
    act(() => result.current.pickPhoto("waist", true));
    expect(result.current.staleWarning).toBe(false);
  });

  it("sends the photo reading picked for one measure, and only that one", async () => {
    createRequest.mockResolvedValue({ id: "req-1", order_number: "APR-1100" });
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() => expect(result.current.measures.length).toBe(2));
    act(() => result.current.pickPhoto("waist", true));
    expect(result.current.measures[0].value_cm).toBe(78);
    await act(() => result.current.submit());
    expect(createRequest.mock.calls[0][1].photo_measures).toEqual(["waist"]);
  });

  it("gates step 2 on a complete delivery address", async () => {
    listOrders.mockResolvedValue({ items: [], next_cursor: null });
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() => expect(result.current.measures.length).toBe(2));
    act(() => result.current.next());
    expect(result.current.step).toBe(1);
    expect(result.current.canContinue).toBe(false);
    act(() =>
      result.current.setDetails({
        ...result.current.details,
        delivery,
      }),
    );
    expect(result.current.canContinue).toBe(true);
  });

  it("names the required delivery fields still empty", async () => {
    listOrders.mockResolvedValue({ items: [], next_cursor: null });
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() => expect(result.current.measures.length).toBe(2));
    expect(result.current.missingDelivery).toEqual([
      "Recipient name",
      "Phone",
      "Address line 1",
      "City",
      "State",
      "Country",
    ]);
    act(() =>
      result.current.setDetails({
        ...result.current.details,
        delivery: { ...delivery, state: "" },
      }),
    );
    expect(result.current.missingDelivery).toEqual(["State"]);
  });

  it("a look whose designer takes no requests cannot be continued from step 1", async () => {
    lookOptions.mockResolvedValue({
      fabrics: [],
      colours: [],
      takesRequests: false,
    });
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() => expect(result.current.measures.length).toBe(2));
    await waitFor(() => expect(result.current.look.takesRequests).toBe(false));
    expect(result.current.canContinue).toBe(false);
  });

  it("submits with one idempotency key and surfaces the created order", async () => {
    createRequest.mockResolvedValue({ id: "req-1", order_number: "APR-1100" });
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() => expect(result.current.measures.length).toBe(2));
    await waitFor(() => expect(result.current.details.fabric).toBe("Aso Oke"));
    act(() =>
      result.current.setDetails({ ...result.current.details, delivery }),
    );
    await act(() => result.current.submit());
    expect(createRequest.mock.calls[0][1]).toMatchObject({
      fabric: "Aso Oke",
      colour: "Indigo",
    });
    expect(result.current.createdOrder?.id).toBe("req-1");
    expect(createRequest.mock.calls[0][1]).not.toHaveProperty("photo_measures");
    const key = createRequest.mock.calls[0][2];
    expect(typeof key).toBe("string");
    expect((key as string).length).toBeGreaterThan(10);
  });

  it("maps the failure taxonomy (duplicate_request keeps the code)", async () => {
    createRequest.mockRejectedValue(
      new ApiError(
        "duplicate_request",
        "You already have an open request",
        409,
      ),
    );
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() => expect(result.current.measures.length).toBe(2));
    act(() =>
      result.current.setDetails({ ...result.current.details, delivery }),
    );
    await act(() => result.current.submit());
    expect(result.current.failure?.code).toBe("duplicate_request");
    expect(result.current.createdOrder).toBeNull();
  });

  it("snapshot_invalid returns to step 1 and reads the vault again", async () => {
    createRequest.mockRejectedValue(
      new ApiError("snapshot_invalid", "Session unusable", 422),
    );
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() => expect(result.current.measures.length).toBe(2));
    act(() =>
      result.current.setDetails({ ...result.current.details, delivery }),
    );
    act(() => result.current.next());
    act(() => result.current.next());
    expect(result.current.step).toBe(2);
    await act(() => result.current.submit());
    expect(result.current.step).toBe(0);
    expect(result.current.failure?.code).toBe("snapshot_invalid");
    await waitFor(() => expect(measurements).toHaveBeenCalledTimes(2));
  });

  it("address_invalid returns to the delivery step with the API's field errors", async () => {
    createRequest.mockRejectedValue(
      new ApiError(
        "address_invalid",
        "The delivery address needs fixing",
        422,
        {
          fields: [
            { field: "postal_code", message: "Required, for example 100001" },
          ],
        },
      ),
    );
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() => expect(result.current.measures.length).toBe(2));
    act(() =>
      result.current.setDetails({ ...result.current.details, delivery }),
    );
    act(() => result.current.next());
    act(() => result.current.next());
    await act(() => result.current.submit());
    expect(result.current.step).toBe(1);
    expect(result.current.addressErrors).toEqual({
      postal_code: "Required, for example 100001",
    });
    act(() =>
      result.current.setDelivery({ ...delivery, postal_code: "100001" }),
    );
    expect(result.current.addressErrors).toEqual({});
  });

  it("a country an earlier order typed as a name is sent as its ISO code", async () => {
    listOrders.mockResolvedValue({
      items: [{ delivery: { ...delivery, country: "Nigeria" } }],
      next_cursor: null,
    });
    const { result } = renderHook(() => useRequestStepper(post));
    await waitFor(() =>
      expect(result.current.details.delivery.country).toBe("NG"),
    );
  });
});
