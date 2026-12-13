// TEST_MODE twin of the cloud instance requests (APP-002): the same routes,
// rules and answers as api/common (requester list and request, staff queue and
// status change), so the Cloud page and the staff queue run offline.
import {
  INSTANCE_MOVES,
  INSTANCE_NOTES_MAX,
  INSTANCE_REQUEST_STATUSES,
  OPEN_INSTANCE_STATUSES,
  type InstanceRequest,
  type InstanceRequestStatus,
  type InstanceStatusInput,
  type StaffInstanceRequest,
} from "@/models/entities/cloud";
import type { Account, Notification } from "@/models";
import { uuid } from "@/lib/uuid";
import { MockApiError } from "./http";
import { daysAgo } from "./seed";

interface MockInstanceRequest extends InstanceRequest {
  account_id: string;
}

/** What the requests read of the store they sit in. */
export interface CloudHost {
  accountByUsername(username: string): Account;
  accounts: Account[];
  notifications: Notification[];
}

const id = (prefix: string) => `${prefix}-${uuid().slice(0, 8)}`;

/** A request as the API shows it: without the account it belongs to. */
function shown(row: MockInstanceRequest): InstanceRequest {
  return {
    id: row.id,
    status: row.status,
    notes: row.notes,
    instance_url: row.instance_url,
    staff_note: row.staff_note,
    created_at: row.created_at,
    updated_at: row.updated_at,
  };
}

/** The line the requester reads for a status, as the API words it. */
export function instanceNoticeText(
  status: InstanceRequestStatus,
  address: string,
  why: string,
): string {
  switch (status) {
    case "provisioning":
      return "Your cloud instance is being set up";
    case "active":
      return `Your cloud instance is ready at ${address}`;
    case "rejected":
      return `Your cloud instance request was not approved: ${why}`;
    case "cancelled":
      return "Your cloud instance request was cancelled";
    default:
      return "Your cloud instance was shut down";
  }
}

export class CloudRequests {
  requests: MockInstanceRequest[] = [];

  constructor(private host: CloudHost) {
    this.seed();
  }

  /** Two requests from other people, so the staff queue has rows to work. */
  private seed() {
    const add = (
      username: string,
      notes: string,
      status: InstanceRequestStatus,
      daysOld: number,
    ) => {
      const owner = this.host.accounts.find((a) => a.username === username);
      if (!owner) return;
      const at = daysAgo(daysOld);
      this.requests.push({
        id: id("inst"),
        account_id: owner.id,
        status,
        notes,
        instance_url: "",
        staff_note: "",
        created_at: at,
        updated_at: at,
      });
    };
    add(
      "amara.designs",
      "A private instance for my studio, with a team of four.",
      "provisioning",
      3,
    );
    add(
      "tunde.o",
      "We would like to run Apparule for our tailoring shop.",
      "queued",
      1,
    );
  }

  private requireStaff(username: string): Account {
    const account = this.host.accountByUsername(username);
    if (!account.is_staff) {
      throw new MockApiError("forbidden", "Moderation is staff-only", 403);
    }
    return account;
  }

  private mineOf(username: string): InstanceRequest[] {
    const account = this.host.accountByUsername(username);
    return this.requests
      .filter((r) => r.account_id === account.id)
      .sort((a, b) => b.created_at.localeCompare(a.created_at))
      .map(shown);
  }

  /** GET /instance-requests: the caller's own, newest first. */
  list(username: string) {
    return { items: this.mineOf(username), next_cursor: null };
  }

  /** POST /instance-requests: consent-gated, at most 2000 characters of notes. */
  request(username: string, notes: string): InstanceRequest {
    const account = this.host.accountByUsername(username);
    const documents = new Set(account.consent.map((c) => c.document));
    if (!documents.has("tos") || !documents.has("privacy")) {
      throw new MockApiError(
        "consent_required",
        "Accept the terms and privacy policy first",
        403,
      );
    }
    if ([...notes].length > INSTANCE_NOTES_MAX) {
      throw new MockApiError(
        "validation_failed",
        "notes are at most 2000 characters",
        422,
      );
    }
    const at = new Date().toISOString();
    const row: MockInstanceRequest = {
      id: id("inst"),
      account_id: account.id,
      status: "queued",
      notes,
      instance_url: "",
      staff_note: "",
      created_at: at,
      updated_at: at,
    };
    this.requests.push(row);
    return shown(row);
  }

  private staffRow(row: MockInstanceRequest): StaffInstanceRequest {
    const owner = this.host.accounts.find((a) => a.id === row.account_id)!;
    return {
      ...shown(row),
      requester: {
        account_id: owner.id,
        username: owner.username,
        display_name: owner.display_name,
        email: owner.email,
      },
    };
  }

  /** GET /moderation/instance-requests: open first and oldest first. */
  queue(username: string, status: string | null) {
    this.requireStaff(username);
    if (
      status &&
      !INSTANCE_REQUEST_STATUSES.includes(status as InstanceRequestStatus)
    ) {
      throw new MockApiError(
        "validation_failed",
        "status is queued, provisioning, active, rejected, cancelled or deprovisioned",
        422,
      );
    }
    const open = (r: MockInstanceRequest) =>
      OPEN_INSTANCE_STATUSES.includes(r.status) ? 0 : 1;
    const items = this.requests
      .filter((r) => !status || r.status === status)
      .sort(
        (a, b) => open(a) - open(b) || a.created_at.localeCompare(b.created_at),
      )
      .map((r) => this.staffRow(r));
    return { items, next_cursor: null };
  }

  /** POST /moderation/instance-requests/{id}/status. */
  setStatus(
    username: string,
    requestId: string,
    input: Partial<InstanceStatusInput>,
  ): StaffInstanceRequest {
    this.requireStaff(username);
    const status = input.status as InstanceRequestStatus | undefined;
    if (
      !status ||
      status === "queued" ||
      !INSTANCE_REQUEST_STATUSES.includes(status)
    ) {
      throw new MockApiError(
        "validation_failed",
        "status is provisioning, active, rejected, cancelled or deprovisioned",
        422,
      );
    }
    const why = (input.note ?? "").trim();
    if ([...why].length > 500) {
      throw new MockApiError(
        "validation_failed",
        "Note is at most 500 characters",
        422,
      );
    }
    const typed = (input.instance_url ?? "").trim();
    if (typed && !/^https?:\/\/[^\s/]+/.test(typed)) {
      throw new MockApiError(
        "validation_failed",
        "Instance address must be a web address starting with http:// or https://",
        422,
      );
    }
    if (status === "active" && !typed) {
      throw new MockApiError(
        "validation_failed",
        "Add the instance address",
        422,
      );
    }
    if (status === "rejected" && !why) {
      throw new MockApiError(
        "validation_failed",
        "Say why the request was turned down",
        422,
      );
    }
    const row = this.requests.find((r) => r.id === requestId);
    if (!row) throw new MockApiError("not_found", "Not found", 404);
    if (!(INSTANCE_MOVES[row.status] as readonly string[]).includes(status)) {
      throw new MockApiError(
        "invalid_transition",
        `Cannot move an instance request from ${row.status} to ${status}`,
        409,
      );
    }
    const address = typed || row.instance_url;
    row.status = status;
    row.instance_url = address;
    row.staff_note = why;
    row.updated_at = new Date().toISOString();
    this.host.notifications.unshift({
      id: id("ntf"),
      account_id: row.account_id,
      kind: "instance_request",
      payload_ref: row.id,
      text: instanceNoticeText(status, address, why),
      actor: null,
      thumb_url: null,
      read_at: null,
      created_at: row.updated_at,
    });
    return this.staffRow(row);
  }
}
