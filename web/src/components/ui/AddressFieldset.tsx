"use client";

// AddressFieldset — design.md §8.2: context delivery (request stepper —
// frozen per order) / profile location (city + state + country · "near me"
// explainer, X-10 tier 1) · NG-state select · prefill-from-last-order.
import { useId } from "react";
import clsx from "clsx";
import type { DeliveryAddress } from "@/models";
import { FormRow } from "./FormRow";
import { Input } from "./Input";
import { Select } from "./Select";
import { useCountries } from "@/controllers/use-countries";
import { countryOptions } from "@/models/entities/reference";
import { phoneExample } from "@/lib/phone-example";
import { postalExample } from "@/lib/postal-example";
import { useT } from "@/i18n/I18nProvider";
import { tNow, N_ } from "@/i18n/marker";

export const NG_STATES = [
  "Abia",
  "Adamawa",
  "Akwa Ibom",
  "Anambra",
  "Bauchi",
  "Bayelsa",
  "Benue",
  "Borno",
  "Cross River",
  "Delta",
  "Ebonyi",
  "Edo",
  "Ekiti",
  "Enugu",
  "FCT Abuja",
  "Gombe",
  "Imo",
  "Jigawa",
  "Kaduna",
  "Kano",
  "Katsina",
  "Kebbi",
  "Kogi",
  "Kwara",
  "Lagos",
  "Nasarawa",
  "Niger",
  "Ogun",
  "Ondo",
  "Osun",
  "Oyo",
  "Plateau",
  "Rivers",
  "Sokoto",
  "Taraba",
  "Yobe",
  "Zamfara",
] as const;

const STATE_OPTIONS = NG_STATES.map((s) => ({ value: s, label: s }));

export type AddressFieldsetContext = "delivery" | "profile-location";

export interface AddressFieldsetProps {
  context: AddressFieldsetContext;
  value: Partial<DeliveryAddress>;
  onChange: (value: Partial<DeliveryAddress>) => void;
  errors?: Partial<Record<keyof DeliveryAddress, string>>;
  /** The recipient field's label: a pickup address names a contact. */
  recipientLabel?: string;
  /** The note under a delivery address. */
  note?: string;
  /** A pickup address also takes the contact email, company and tax ID the customs forms print. */
  carrierDetails?: boolean;
  disabled?: boolean;
  className?: string;
}

export function AddressFieldset({
  context,
  value,
  onChange,
  errors = {},
  recipientLabel = N_("Recipient name"),
  note = N_(
    "Saved with this order — address changes never affect placed orders",
  ),
  carrierDetails,
  disabled,
  className,
}: AddressFieldsetProps) {
  const t = useT();
  const set = (patch: Partial<DeliveryAddress>) =>
    onChange({ ...value, ...patch });
  // Programmatic label→control association (semantic-forms rule).
  const idBase = useId();
  const fieldId = (name: string) => `${idBase}-${name}`;
  const countries = useCountries();

  return (
    <fieldset
      data-context={context}
      disabled={disabled}
      className={clsx("flex flex-col gap-4", className)}
    >
      {/* Figma master (74:801): address → city → state → country → phone,
          stacked full-width; recipient/line-2 are web data-model additions */}
      {context === "delivery" ? (
        <>
          <FormRow
            label={recipientLabel}
            htmlFor={fieldId("recipient")}
            required
          >
            <Input
              id={fieldId("recipient")}
              value={value.recipient_name ?? ""}
              onChange={(e) => set({ recipient_name: e.target.value })}
              placeholder={t("Full name")}
              error={errors.recipient_name}
            />
          </FormRow>
          <FormRow
            label={tNow("Address line 1")}
            htmlFor={fieldId("line1")}
            required
          >
            <Input
              id={fieldId("line1")}
              value={value.line1 ?? ""}
              onChange={(e) => set({ line1: e.target.value })}
              placeholder={t("14 Adeola Odeku St")}
              error={errors.line1}
            />
          </FormRow>
          <FormRow label={t("Address line 2")} htmlFor={fieldId("line2")}>
            <Input
              id={fieldId("line2")}
              value={value.line2 ?? ""}
              onChange={(e) => set({ line2: e.target.value })}
              placeholder={t("Apartment, landmark (optional)")}
            />
          </FormRow>
        </>
      ) : null}
      <FormRow
        label={t("City")}
        htmlFor={fieldId("city")}
        required={context === "delivery"}
      >
        <Input
          id={fieldId("city")}
          value={value.city ?? ""}
          onChange={(e) => set({ city: e.target.value })}
          placeholder={t("Ikeja")}
          error={errors.city}
        />
      </FormRow>
      <FormRow label={tNow("State")} required={context === "delivery"}>
        {/* The state list is Nigeria's; anywhere else the state is typed. */}
        {value.country === "NG" ? (
          <Select
            aria-label={t("State")}
            options={STATE_OPTIONS}
            value={value.state || undefined}
            onValueChange={(state) => set({ state })}
            placeholder={t("Select a state")}
            error={errors.state}
            disabled={disabled}
          />
        ) : (
          <Input
            aria-label={t("State")}
            value={value.state ?? ""}
            onChange={(e) => set({ state: e.target.value })}
            error={errors.state}
          />
        )}
      </FormRow>
      <FormRow label={tNow("Country")} required={context === "delivery"}>
        <Select
          searchable
          aria-label={t("Country")}
          options={countryOptions(countries, value.country)}
          value={value.country || undefined}
          onValueChange={(country) => set({ country })}
          placeholder={t("Select your country")}
          error={errors.country}
          disabled={disabled}
        />
      </FormRow>
      {context === "delivery" ? (
        <FormRow
          label={tNow("Postal code")}
          htmlFor={fieldId("postal")}
          required
        >
          <Input
            id={fieldId("postal")}
            value={value.postal_code ?? ""}
            onChange={(e) => set({ postal_code: e.target.value })}
            placeholder={postalExample(value.country) ?? t("Postal code")}
            autoComplete="postal-code"
            error={errors.postal_code}
          />
        </FormRow>
      ) : null}
      {context === "delivery" ? (
        <>
          <FormRow label={tNow("Phone")} htmlFor={fieldId("phone")} required>
            <Input
              id={fieldId("phone")}
              value={value.phone ?? ""}
              onChange={(e) => set({ phone: e.target.value })}
              placeholder={phoneExample(value.country)}
              error={errors.phone}
            />
          </FormRow>
          {carrierDetails ? (
            <>
              <FormRow label={tNow("Email")} htmlFor={fieldId("email")}>
                <Input
                  id={fieldId("email")}
                  type="email"
                  value={value.email ?? ""}
                  onChange={(e) => set({ email: e.target.value })}
                  placeholder={t("you@example.com")}
                  autoComplete="email"
                  error={errors.email}
                />
              </FormRow>
              <FormRow label={tNow("Company")} htmlFor={fieldId("company")}>
                <Input
                  id={fieldId("company")}
                  value={value.company ?? ""}
                  onChange={(e) => set({ company: e.target.value })}
                  placeholder={t("Optional")}
                  error={errors.company}
                />
              </FormRow>
              <FormRow label={tNow("Tax ID")} htmlFor={fieldId("tax-id")}>
                <Input
                  id={fieldId("tax-id")}
                  value={value.tax_id ?? ""}
                  onChange={(e) => set({ tax_id: e.target.value })}
                  placeholder={t("Optional")}
                  error={errors.tax_id}
                />
              </FormRow>
            </>
          ) : null}
          <p className="text-caption text-text-2">{note}</p>
        </>
      ) : (
        <div className="flex flex-col gap-1">
          <p className="text-caption text-text-2">
            {t("Used to recommend designers near you")}
          </p>
          <p className="text-caption text-text-2">
            {t("Pre-fills from your last order")}
          </p>
        </div>
      )}
    </fieldset>
  );
}
