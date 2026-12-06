"use client";

// ProfileBar — Figma "Header" of the profile screens: Create at the left on
// your own profile (a back chevron on another's), the @handle in the middle
// (with a chevron on your own), and the More control at the right.
import { ChevronDown, ChevronLeft, Ellipsis, Plus } from "lucide-react";
import { IconButton } from "@/components/ui/IconButton";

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
  return (
    <header className="flex h-[52px] items-center justify-between px-2 py-1">
      <div className="flex h-11 w-11 items-center">
        {own ? (
          <IconButton aria-label="Create" onClick={onCreate}>
            <Plus size={24} aria-hidden />
          </IconButton>
        ) : (
          <IconButton aria-label="Back" onClick={onBack}>
            <ChevronLeft size={24} aria-hidden />
          </IconButton>
        )}
      </div>
      <h1 className="flex min-w-0 items-center gap-1 font-display text-[18px] font-bold leading-[22px] text-text">
        <span className="truncate">@{handle}</span>
        {own ? (
          <ChevronDown size={16} aria-hidden className="shrink-0" />
        ) : null}
      </h1>
      <div className="flex h-11 w-11 items-center justify-end">
        {onMore ? (
          <IconButton aria-label="More" onClick={onMore}>
            <Ellipsis size={24} aria-hidden />
          </IconButton>
        ) : null}
      </div>
    </header>
  );
}
