import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";
import { GARMENTS } from "@/mocks/shipping";
import { ordersRepo } from "@/models/repositories/orders-repo";
import {
  CustomsDialog,
  fieldMap,
  hsOptions,
  ParcelDialog,
} from "./ShippingEditDialogs";

const parcel = {
  garment_type: "dress",
  weight_g: 600,
  length_cm: 40,
  width_cm: 30,
  height_cm: 8,
};
const item = {
  description: "Ankara dress",
  hs_code: "620442",
  origin_country: "NG",
  quantity: 1,
  declared_cents: 4_000_000,
};

beforeEach(() => {
  vi.spyOn(ordersRepo, "shippingGarments").mockResolvedValue(GARMENTS);
});

describe("hsOptions", () => {
  it("lists each mapped code once, with the garments and fibres it is for", () => {
    const options = hsOptions(GARMENTS);
    const codes = options.map((o) => o.value);
    expect(new Set(codes).size).toBe(codes.length);
    expect(codes).toContain("620442");
    expect(codes).toContain("621139");
    expect(options.find((o) => o.value === "620442")?.label).toMatch(
      /Dress, cotton · Gown, cotton/,
    );
    // headwear has one code for every fibre
    expect(options.find((o) => o.value === "650500")?.label).toContain(
      "Headwear",
    );
  });
});

describe("fieldMap", () => {
  it("keeps the API's field names whole", () => {
    const error = new ApiError("customs_invalid", "x", 422, {
      fields: [
        {
          field: "customs[0].hs_code",
          message: "An HS code has 6, 8 or 10 digits",
        },
      ],
    });
    expect(fieldMap(error)).toEqual({
      "customs[0].hs_code": "An HS code has 6, 8 or 10 digits",
    });
    expect(fieldMap(new Error("plain"))).toEqual({});
  });
});

describe("ParcelDialog", () => {
  it("sends the weight and the sides as numbers, each field with its help", async () => {
    const onSubmit = vi.fn().mockResolvedValue(undefined);
    render(
      <ParcelDialog
        open
        onOpenChange={vi.fn()}
        parcel={parcel}
        onSubmit={onSubmit}
      />,
    );
    expect(
      screen.getByText("Packed, between 50 and 30 000 grams."),
    ).toBeInTheDocument();
    expect(
      screen.getByText("Longest side, 1 to 120 centimetres."),
    ).toBeInTheDocument();
    const weight = screen.getByLabelText("Weight");
    await userEvent.clear(weight);
    await userEvent.type(weight, "1800");
    await userEvent.click(screen.getByRole("button", { name: "Save Parcel" }));
    await waitFor(() => expect(onSubmit).toHaveBeenCalled());
    expect(onSubmit).toHaveBeenCalledWith({ ...parcel, weight_g: 1800 });
  });

  it("shows what the API refused beside the field", async () => {
    const onSubmit = vi.fn().mockRejectedValue(
      new ApiError("parcel_invalid", "x", 422, {
        fields: [{ field: "weight_g", message: "Between 50 g and 30 kg" }],
      }),
    );
    render(
      <ParcelDialog
        open
        onOpenChange={vi.fn()}
        parcel={parcel}
        onSubmit={onSubmit}
      />,
    );
    await userEvent.click(screen.getByRole("button", { name: "Save Parcel" }));
    expect(
      await screen.findByText("Between 50 g and 30 kg"),
    ).toBeInTheDocument();
  });
});

describe("CustomsDialog", () => {
  it("fills the declared value in the major unit and sends it back in minor units", async () => {
    const onSubmit = vi.fn().mockResolvedValue(undefined);
    render(
      <CustomsDialog
        open
        onOpenChange={vi.fn()}
        items={[item]}
        currency="NGN"
        onSubmit={onSubmit}
      />,
    );
    expect(screen.getByLabelText("Declared value (NGN)")).toHaveValue("40000");
    expect(screen.getByText(/Six, eight or ten digits/)).toBeInTheDocument();
    const contents = screen.getByLabelText("Contents");
    await userEvent.clear(contents);
    await userEvent.type(contents, "Cotton dress, blue");
    await userEvent.click(screen.getByRole("button", { name: "Save Customs" }));
    await waitFor(() => expect(onSubmit).toHaveBeenCalled());
    expect(onSubmit).toHaveBeenCalledWith([
      { ...item, description: "Cotton dress, blue" },
    ]);
  });

  it("puts a refusal beside the item field it names", async () => {
    const onSubmit = vi.fn().mockRejectedValue(
      new ApiError("customs_invalid", "x", 422, {
        fields: [
          {
            field: "customs[0].hs_code",
            message: "An HS code has 6, 8 or 10 digits",
          },
        ],
      }),
    );
    render(
      <CustomsDialog
        open
        onOpenChange={vi.fn()}
        items={[item]}
        currency="NGN"
        onSubmit={onSubmit}
      />,
    );
    await userEvent.click(screen.getByRole("button", { name: "Save Customs" }));
    expect(
      await screen.findByText("An HS code has 6, 8 or 10 digits"),
    ).toBeInTheDocument();
  });
});
