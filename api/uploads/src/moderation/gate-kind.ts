import type { TargetKind } from "../ticket/ticket.service";
import type { GateKind } from "./verdict";

const ROUTES: Record<TargetKind, GateKind | null> = {
  post_media: "post",
  attachment: "attachment",
  capture: null,
};

/**
 * Routing by upload kind (ruling C25). The ticket says what an upload is
 * for: post media gets the fashion and safety checks, a thread attachment
 * gets safety only, and the two measurement photos skip the gate (null):
 * they are private and only the measurement pipeline reads them.
 */
export const gateKindFor = (kind: TargetKind): GateKind | null => ROUTES[kind];
