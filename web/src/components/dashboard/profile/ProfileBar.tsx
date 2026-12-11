"use client";

// ProfileBar — Figma "Header" of the profile screens, and the profile's page
// header on the desktop scaffold. Under 744: Create at the left on your own
// profile (a back chevron on another's), the @handle in the middle (with a
// chevron on your own) and More at the right. From 744 the @handle is the
// page title at the content edge (Title/24), a back arrow before it only on
// another account's profile (a drill-in; your own opens from the rail), and
// Create and More sit at the right. One element at every width, so the page
// carries one h1 and one of each control.
import clsx from "clsx";
import { ChevronDown, ChevronLeft, Ellipsis, Plus } from "@/components/icons";
import { PHONE_TOP_BAR } from "@/components/ui/FloatingBar";
import { BLEED_GUTTER } from "@/components/dashboard/page-scaffold";
import { IconButton } from "@/components/ui/IconButton";
import { useHideOnScroll } from "@/components/ui/useHideOnScroll";
import { useT } from "@/i18n/I18nProvider";

export interface ProfileBarProps {
  handle: string;
  own: boolean;
  onCreate: () => void;
  onBack: () => void;
  onMore?: () => void;
}

export function ProfileBar({
  handle,
  own,
  onCreate,
  onBack,
  onMore,
}: ProfileBarProps) {
  const t = useT();
  const { barProps } = useHideOnScroll({ below: 744 });
  return (
    <header
      {...barProps}
      data-page-header=""
      className={clsx(
        PHONE_TOP_BAR,
        "flex h-top-bar shrink-0 items-center justify-between px-3 md:h-auto md:min-h-10 md:justify-start md:gap-3 md:py-0",
        BLEED_GUTTER,
        "lg:px-0",
      )}
    >
      <div
        className={clsx(
          "flex h-11 w-11 items-center",
          own ? "md:order-3 md:w-auto" : "md:-ms-4.5 md:-me-0.5 md:w-auto",
        )}
      >
        {own ? (
          <IconButton aria-label={t("Create")} onClick={onCreate}>
            <Plus size={24} aria-hidden />
          </IconButton>
        ) : (
          // from 744 the arrow's glyph meets the content edge, as the scaffold's 40 px arrow does
          <IconButton aria-label={t("Back")} onClick={onBack}>
            <ChevronLeft size={24} aria-hidden />
          </IconButton>
        )}
      </div>
      <h1 className="flex min-w-0 items-center gap-1 font-display text-body-lg font-semibold leading-[22px] text-text md:order-2 md:flex-1 md:text-title-lg md:font-semibold md:leading-[30px]">
        <span className="truncate">@{handle}</span>
        {own ? (
          <ChevronDown size={16} aria-hidden className="shrink-0 md:hidden" />
        ) : null}
      </h1>
      <div className="flex h-11 w-11 items-center justify-end md:order-4 md:w-auto">
        {onMore ? (
          <IconButton aria-label={t("More")} onClick={onMore}>
            <Ellipsis size={24} aria-hidden />
          </IconButton>
        ) : null}
      </div>
    </header>
  );
}
