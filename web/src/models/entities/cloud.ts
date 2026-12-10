// INSTANCE_REQUEST — data-model.md §6.5; api.md §2.1 (APP-002). A signed-in
// person asks for a hosted Apparule Cloud instance; staff provision it by hand
// and move the request along the status enum.

export type InstanceRequestStatus =
  | "queued"
  | "provisioning"
  | "active"
  | "rejected"
  | "cancelled"
  | "deprovisioned";

export const INSTANCE_REQUEST_STATUSES: readonly InstanceRequestStatus[] = [
  "queued",
  "provisioning",
  "active",
  "rejected",
  "cancelled",
  "deprovisioned",
];

/** Open requests are the ones staff still have work on. */
export const OPEN_INSTANCE_STATUSES: readonly InstanceRequestStatus[] = [
  "queued",
  "provisioning",
];

/** The moves staff may make from each status, as the API allows them. */
export const INSTANCE_MOVES: Record<
  InstanceRequestStatus,
  readonly Exclude<InstanceRequestStatus, "queued">[]
> = {
  queued: ["provisioning", "rejected", "cancelled"],
  provisioning: ["active", "rejected", "cancelled"],
  active: ["deprovisioned"],
  rejected: [],
  cancelled: [],
  deprovisioned: [],
};

export interface InstanceRequest {
  id: string;
  status: InstanceRequestStatus;
  /** What the requester wrote (at most 2000 characters). */
  notes: string;
  /** The provisioned instance's address, set once the request is active. */
  instance_url: string;
  /** What staff told the requester about the status. */
  staff_note: string;
  created_at: string;
  updated_at: string;
}

/** A request in the staff queue: who asked rides along (staff only). */
export interface StaffInstanceRequest extends InstanceRequest {
  requester: {
    account_id: string;
    username: string;
    display_name: string;
    email: string;
  };
}

/** The body of a staff status change. */
export interface InstanceStatusInput {
  status: Exclude<InstanceRequestStatus, "queued">;
  /** Required when the request goes active (an http or https address). */
  instance_url?: string;
  /** Required when the request is rejected; at most 500 characters. */
  note?: string;
}

/** Longest request note the API takes. */
export const INSTANCE_NOTES_MAX = 2000;
