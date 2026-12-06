"use client";

// What every open pane needs about the signed-in viewer and the order.
import { useEffect } from "react";
import { useAuth } from "@/auth/AuthContext";
import type { CommissionRequest } from "@/models";
import { useOptionalOrdersFrame } from "./OrdersFrame";
import type { OrdersRole } from "./orders-copy";

export function useViewerRole(order: CommissionRequest | null): {
  role: OrdersRole;
  viewerIsCustomer: boolean;
  viewerPartyId: string | null;
  counterparty: string;
} {
  const { account } = useAuth();
  const frame = useOptionalOrdersFrame();
  const openAs = frame?.openAs;
  const viewerIsCustomer =
    order !== null && account?.username === order.customer.username;
  const role: OrdersRole = viewerIsCustomer ? "customer" : "designer";
  const known = order !== null;
  // The list beside the pane follows the side this order is viewed from.
  useEffect(() => {
    if (known) openAs?.(role);
  }, [known, role, openAs]);
  return {
    role,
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
