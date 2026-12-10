"use client";

// The status of a cloud instance request: a tinted pill with a Title Case label.
import clsx from "clsx";
import type { InstanceRequestStatus } from "@/models";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const LABEL: Record<InstanceRequestStatus, string> = {
  queued: N_("Queued"),
  provisioning: N_("Provisioning"),
  active: N_("Active"),
  rejected: N_("Rejected"),
  cancelled: N_("Cancelled"),
  deprovisioned: N_("Deprovisioned"),
};

const TINT: Record<InstanceRequestStatus, string> = {
  queued: "text-text-2-text bg-raised",
  provisioning: "text-text bg-accent-tint",
  active: "text-success-text bg-fits-tint",
  rejected: "text-error bg-error/14",
  cancelled: "text-text-2-text bg-raised",
  deprovisioned: "text-text-2-text border border-border",
};

export function InstanceStatusPill({
  status,
  className,
}: {
  status: InstanceRequestStatus;
  className?: string;
}) {
  const t = useT();
  return (
    <span
      data-testid="instance-status"
      data-status={status}
      className={clsx(
        "inline-flex h-6 shrink-0 items-center rounded-pill px-2 text-micro font-semibold",
        TINT[status],
        className,
      )}
    >
      {t(LABEL[status])}
    </span>
  );
}
