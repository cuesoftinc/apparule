"use client";

// ProfileMenu — the More control of a profile (your own: Measurement Vault,
// Notifications, Orders, Earnings, Settings; another's: Share Profile, Request
// an Outfit, Report Profile, Block). From 744 the rows drop down from the
// button; on a phone they rise as a bottom sheet.
import { useState } from "react";
import { Ellipsis, type IconComponent } from "@/components/icons";
import { IconButton } from "@/components/ui/IconButton";
import { MenuItem, Popover } from "@/components/ui/Popover";
import { Sheet } from "@/components/ui/Sheet";
import { useMediaQuery } from "@/components/reels/use-media-query";
import { useT } from "@/i18n/I18nProvider";

export interface ProfileMenuEntry {
  label: string;
  icon: IconComponent;
  onSelect: () => void;
  /** A danger row (Block). */
  destructive?: boolean;
}

export function ProfileMenu({
  title,
  entries,
}: {
  title: string;
  entries: ProfileMenuEntry[];
}) {
  const t = useT();
  const [open, setOpen] = useState(false);
  const wide = useMediaQuery("(min-width: 744px)");
  const rows = (
    <div
      role="menu"
      aria-label={title}
      className="flex flex-col divide-y divide-border"
    >
      {entries.map((entry) => (
        <MenuItem
          key={entry.label}
          label={entry.label}
          icon={entry.icon}
          destructive={entry.destructive}
          onSelect={() => {
            setOpen(false);
            entry.onSelect();
          }}
        />
      ))}
    </div>
  );
  const more = (
    <IconButton aria-label={t("More")} onClick={() => !wide && setOpen(true)}>
      <Ellipsis size={24} aria-hidden />
    </IconButton>
  );
  return wide ? (
    <Popover open={open} onOpenChange={setOpen} trigger={more} align="end">
      {rows}
    </Popover>
  ) : (
    <>
      {more}
      <Sheet open={open} onOpenChange={setOpen} title={title}>
        {rows}
      </Sheet>
    </>
  );
}
