"use client";

// The designer's pickup address (R48): where the carrier collects the parcel.
// Needed before a shopper can be quoted shipping; one address for every order.
import { useEffect, useState } from "react";
import { MapPin } from "@/components/icons";
import type { ShippingAddress } from "@/models";
import { ordersRepo } from "@/models/repositories/orders-repo";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { AddressDialog, fromShipping, toShipping } from "./AddressDialog";
import { Bone } from "@/components/ui/Skeleton";
import { PaneSection } from "./OrderPane";
import { tNow } from "@/i18n/marker";

export function PickupAddress() {
  const [address, setAddress] = useState<ShippingAddress | null | undefined>(
    undefined,
  );
  const [editing, setEditing] = useState(false);

  useEffect(() => {
    let live = true;
    ordersRepo.shipFrom().then(
      (r) => live && setAddress(r.ship_from),
      () => live && setAddress(null),
    );
    return () => {
      live = false;
    };
  }, []);

  return (
    <section aria-label={tNow("Pickup address")} data-testid="pickup-address">
      <PaneSection>{tNow("Pickup address")}</PaneSection>
      {address === undefined ? (
        <div
          role="status"
          aria-busy="true"
          aria-label={tNow("Loading")}
          className="flex items-center gap-3 px-page py-3 md:px-0"
        >
          <Bone className="size-6 shrink-0 rounded-pill" />
          <div className="flex flex-1 flex-col gap-2">
            <Bone className="h-4 w-32 rounded-pill" />
            <Bone className="h-3 w-48 rounded-pill" />
          </div>
        </div>
      ) : (
        <div className="md:-mx-4">
          <SettingsRow
            icon={MapPin}
            title={address ? address.name : tNow("Add a pickup address")}
            subtitle={
              address
                ? [
                    address.line1,
                    address.city,
                    address.postal_code,
                    address.country,
                  ]
                    .filter(Boolean)
                    .join(", ")
                : tNow("Shoppers can’t be quoted shipping until you do")
            }
            chevron
            onClick={() => setEditing(true)}
            testId="pickup-row"
          />
        </div>
      )}
      {editing ? (
        <AddressDialog
          open
          onOpenChange={setEditing}
          title={tNow("Pickup Address")}
          initial={fromShipping(address)}
          recipientLabel={tNow("Contact name")}
          carrierDetails
          note={tNow(
            "The carrier collects parcels here and prints it on the label",
          )}
          onSubmit={async (d) => {
            const saved = await ordersRepo.setShipFrom(toShipping(d));
            setAddress(saved.ship_from);
          }}
        />
      ) : null}
    </section>
  );
}
