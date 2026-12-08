"use client";

// ProfileMenuSheet — the More control of a profile: rows in a centred sheet
// (your own: Measurement Vault, Notifications, Orders, Earnings, Settings;
// another's: Share Profile, Request an Outfit, Report Profile, Block).
import type { ComponentType } from "react";
import { MenuItem } from "@/components/ui/Popover";
import { Sheet } from "@/components/ui/Sheet";

export interface ProfileMenuEntry {
  label: string;
  icon: ComponentType<{ size?: number | string; className?: string }>;
  onSelect: () => void;
  /** A danger row (Block). */
  destructive?: boolean;
}

export function ProfileMenuSheet({
  open,
  title,
  entries,
  onClose,
}: {
  open: boolean;
  title: string;
  entries: ProfileMenuEntry[];
  onClose: () => void;
}) {
  return (
    <Sheet
      open={open}
      onOpenChange={(next) => {
        if (!next) onClose();
      }}
      title={title}
      size="compact"
    >
      <div role="menu" aria-label={title} className="flex flex-col">
        {entries.map((entry) => (
          <MenuItem
            key={entry.label}
            label={entry.label}
            icon={entry.icon}
            destructive={entry.destructive}
            onSelect={() => {
              onClose();
              entry.onSelect();
            }}
          />
        ))}
      </div>
    </Sheet>
  );
}
