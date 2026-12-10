"use client";

// MoreMenu — the overflow of a ButtonGroup: an icon button that opens a menu
// of the secondary actions that do not fit in the row.
import { MoreHorizontal } from "lucide-react";
import { IconButton } from "./IconButton";
import { MenuItem, Popover, type MenuItemProps } from "./Popover";
import { useT } from "@/i18n/I18nProvider";

export function MoreMenu({ items }: { items: MenuItemProps[] }) {
  const t = useT();
  return (
    <Popover
      trigger={
        <IconButton size="sm" aria-label={t("More")} data-testid="more-menu">
          <MoreHorizontal size={20} />
        </IconButton>
      }
    >
      {items.map((item) => (
        <MenuItem key={item.label} {...item} />
      ))}
    </Popover>
  );
}
