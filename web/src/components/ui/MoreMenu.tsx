"use client";

// MoreMenu — the overflow of a ButtonGroup: an icon button that opens a menu
// of the secondary actions that do not fit in the row.
import { useState } from "react";
import { Ellipsis } from "@/components/icons";
import { IconButton } from "./IconButton";
import { MenuItem, Popover, type MenuItemProps } from "./Popover";
import { useT } from "@/i18n/I18nProvider";

export function MoreMenu({ items }: { items: MenuItemProps[] }) {
  const t = useT();
  const [open, setOpen] = useState(false);
  return (
    <Popover
      open={open}
      onOpenChange={setOpen}
      trigger={
        <IconButton size="sm" aria-label={t("More")} data-testid="more-menu">
          <Ellipsis size={20} />
        </IconButton>
      }
    >
      {items.map((item) => (
        <MenuItem
          key={item.label}
          {...item}
          onSelect={() => {
            setOpen(false);
            item.onSelect?.();
          }}
        />
      ))}
    </Popover>
  );
}
