"use client";

// DiscoverSearch — Figma "Search Field" (44 px, raised fill, search glyph,
// the Filters control at the end) and the Recent Searches card that opens
// under it on focus (search, person or place row per term). A typed or
// submitted query swaps the Filters control for Clear. Escape closes the card.
import { useId, useState, type FormEvent } from "react";
import clsx from "clsx";
import { MapPin, Search, SlidersHorizontal, User, X } from "lucide-react";
import type { RecentKind, RecentSearch } from "@/controllers/use-explore";

const KIND_ICON: Record<RecentKind, typeof Search> = {
  search: Search,
  designer: User,
  place: MapPin,
};

export interface DiscoverSearchProps {
  query: string;
  onQueryChange: (query: string) => void;
  onSubmit: (query: string) => void;
  onClear: () => void;
  recent: RecentSearch[];
  onOpenFilters: () => void;
  /** The Filters card narrows or reorders the grid: a dot marks the control. */
  filtersActive?: boolean;
}

export function DiscoverSearch({
  query,
  onQueryChange,
  onSubmit,
  onClear,
  recent,
  onOpenFilters,
  filtersActive = false,
}: DiscoverSearchProps) {
  const [open, setOpen] = useState(false);
  const listId = useId();
  const showRecent = open && recent.length > 0 && query.length === 0;

  const submit = (e: FormEvent) => {
    e.preventDefault();
    onSubmit(query);
    setOpen(false);
  };

  return (
    <div
      className="relative"
      onFocus={() => setOpen(true)}
      onBlur={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget)) setOpen(false);
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape") setOpen(false);
      }}
    >
      <form
        role="search"
        onSubmit={submit}
        className={clsx(
          "flex h-11 items-center gap-2 rounded-[12px] border-2 bg-raised pl-3 pr-1 transition-colors duration-120 ease-standard motion-reduce:transition-none",
          "border-transparent focus-within:border-accent-start",
        )}
      >
        <Search size={20} className="shrink-0 text-text-2" aria-hidden />
        <input
          type="text"
          value={query}
          onChange={(e) => onQueryChange(e.target.value)}
          placeholder="Search designers, looks and events"
          aria-label="Search designers, looks and events"
          aria-expanded={showRecent}
          aria-controls={showRecent ? listId : undefined}
          autoComplete="off"
          enterKeyHint="search"
          className="h-full min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2"
        />
        {query.length > 0 ? (
          <button
            type="button"
            aria-label="Clear search"
            onClick={onClear}
            className="grid size-9 shrink-0 cursor-pointer place-items-center rounded-pill text-text-2 transition-colors duration-120 ease-standard hover:bg-hover hover:text-text active:bg-pressed motion-reduce:transition-none"
          >
            <X size={20} />
          </button>
        ) : (
          <button
            type="button"
            aria-label="Filters"
            onClick={onOpenFilters}
            className="relative grid size-9 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
          >
            <SlidersHorizontal size={20} />
            {filtersActive ? (
              <span
                data-testid="filters-dot"
                className="absolute right-1.5 top-1.5 size-2 rounded-pill bg-accent"
              />
            ) : null}
          </button>
        )}
      </form>
      {showRecent ? (
        <nav
          id={listId}
          aria-label="Recent searches"
          className="absolute inset-x-0 top-full z-20 mt-2 overflow-hidden rounded-[16px] border border-border bg-bg-elev pb-2 shadow-lg"
        >
          <h2 className="px-4 pb-1 pt-4 font-display text-body font-bold text-text">
            Recent Searches
          </h2>
          <ul>
            {recent.map(({ term, kind }) => {
              const Icon = KIND_ICON[kind];
              return (
                <li key={term}>
                  <button
                    type="button"
                    onClick={() => {
                      onQueryChange(term);
                      onSubmit(term);
                      setOpen(false);
                    }}
                    className="flex h-12 w-full cursor-pointer items-center gap-3 px-4 text-left text-body text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
                  >
                    <Icon size={20} className="shrink-0" aria-hidden />
                    <span className="truncate">{term}</span>
                  </button>
                </li>
              );
            })}
          </ul>
        </nav>
      ) : null}
    </div>
  );
}
