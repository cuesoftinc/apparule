"use client";

// The status of a cloud instance request: a tinted pill with a Title Case label.
import type { InstanceRequestStatus } from "@/models";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { PillBadge, type PillTone } from "@/components/ui/StatusPill";

const LABEL: Record<InstanceRequestStatus, string> = {
  queued: N_("Queued"),
  provisioning: N_("Provisioning"),
  active: N_("Active"),
  rejected: N_("Rejected"),
  cancelled: N_("Cancelled"),
  deprovisioned: N_("Deprovisioned"),
};

const TINT: Record<InstanceRequestStatus, PillTone> = {
  queued: "neutral",
  provisioning: "accent",
  active: "success",
  rejected: "error",
  cancelled: "neutral",
  deprovisioned: "outline",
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
    <PillBadge
      data-testid="instance-status"
      data-status={status}
      tone={TINT[status]}
      className={className}
    >
      {t(LABEL[status])}
    </PillBadge>
  );
}
