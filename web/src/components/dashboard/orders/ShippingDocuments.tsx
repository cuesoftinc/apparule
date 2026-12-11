"use client";

// The designer's shipping documents (R123): the label the carrier issued and,
// where it returns one, the commercial invoice. Both open in a new tab from a
// link the API signs; the shopper never gets them.
import { FileText } from "@/components/icons";
import type { Shipment } from "@/models";
import { ButtonLink } from "@/components/ui/Button";
import { PaneSection } from "./OrderPane";
import { tNow } from "@/i18n/marker";

export function ShippingDocuments({ shipment }: { shipment: Shipment }) {
  if (!shipment.label_url) return null;
  return (
    <section
      aria-label={tNow("Shipping Label")}
      data-testid="shipping-documents"
    >
      <PaneSection>{tNow("Shipping Label")}</PaneSection>
      <div className="flex flex-wrap gap-2 px-4 md:px-0">
        <ButtonLink
          kind="secondary"
          href={shipment.label_url}
          target="_blank"
          rel="noopener noreferrer"
          data-testid="label-download"
        >
          <FileText aria-hidden="true" className="size-4" />
          {tNow("Download Label")}
          {shipment.label_format ? (
            <span className="text-caption font-normal text-text-2">
              {shipment.label_format}
            </span>
          ) : null}
        </ButtonLink>
        {shipment.invoice_url ? (
          <ButtonLink
            kind="secondary"
            href={shipment.invoice_url}
            target="_blank"
            rel="noopener noreferrer"
            data-testid="invoice-download"
          >
            <FileText aria-hidden="true" className="size-4" />
            {tNow("Commercial Invoice")}
          </ButtonLink>
        ) : null}
      </div>
    </section>
  );
}
