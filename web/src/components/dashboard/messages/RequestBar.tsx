"use client";

// Request Banner — Figma 278:1463: who wrote, that you do not follow each
// other, what is held until you accept (links and images), that declining
// mutes for 30 days, then Accept and Decline (D71).
import { Lock } from "lucide-react";
import type { AccountRef } from "@/models";
import { Button } from "@/components/ui/Button";
import { Face } from "./parts";

export function RequestBar({
  from,
  working,
  onAccept,
  onDecline,
}: {
  from: AccountRef;
  working: boolean;
  onAccept: () => void;
  onDecline: () => void;
}) {
  return (
    <section
      aria-label="Message request"
      data-testid="request-bar"
      className="flex shrink-0 flex-col gap-3 border-t border-border bg-bg px-4 pb-7 pt-4"
    >
      <div className="flex items-center gap-3">
        <Face src={from.avatar_url} name={from.display_name} size={44} />
        <div className="flex flex-col gap-0.5">
          <p className="text-body font-semibold text-text">
            {from.display_name}
          </p>
          <p className="text-micro text-text-2">You do not follow each other</p>
        </div>
      </div>
      <div className="flex flex-col gap-1">
        <p className="flex items-start gap-2 text-micro text-text-2">
          <Lock size={16} aria-hidden className="shrink-0" />
          Links and images are held until you accept. Keep payments in Apparule.
        </p>
        <p className="text-micro text-text-2">
          Declining mutes this person for 30 days.
        </p>
      </div>
      <div className="flex items-start gap-2">
        <Button
          kind="gradient-primary"
          className="h-[52px] flex-1 rounded-card px-5"
          loading={working}
          onClick={onAccept}
        >
          Accept
        </Button>
        <Button
          kind="tonal"
          className="h-[52px] flex-1 rounded-card px-5"
          disabled={working}
          onClick={onDecline}
        >
          Decline
        </Button>
      </div>
    </section>
  );
}
