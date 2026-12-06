"use client";

// What every open pane needs about the signed-in viewer and the order.
import { useAuth } from "@/auth/AuthContext";
import type { CommissionRequest } from "@/models";
import type { OrdersRole } from "./orders-copy";

export function useViewerRole(order: CommissionRequest | null): {
  role: OrdersRole;
  viewerIsCustomer: boolean;
  viewerPartyId: string | null;
  counterparty: string;
} {
  const { account } = useAuth();
  const viewerIsCustomer =
    order !== null && account?.username === order.customer.username;
  return {
    role: viewerIsCustomer ? "customer" : "designer",
    viewerIsCustomer,
    viewerPartyId: order
      ? viewerIsCustomer
        ? order.customer.id
        : order.designer.id
      : null,
    counterparty: order
      ? viewerIsCustomer
        ? order.designer.username
        : order.customer.username
      : "",
  };
}
