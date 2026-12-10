"use client";

// Tag Models (R24): search the models, pick up to five, and the chosen ones
// show as removable chips. Done hands the picks to the create-look flow, which
// saves them with the look.
import { Pressable } from "@/components/ui/Pressable";
import { Check } from "lucide-react";
import clsx from "clsx";
import { Avatar } from "@/components/ui/Avatar";
import { Button } from "@/components/ui/Button";
import { Chip } from "@/components/ui/Chip";
import { Input } from "@/components/ui/Input";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { Sheet } from "@/components/ui/Sheet";
import { useModelTagPicker } from "@/controllers/use-models";
import type { ModelSummary } from "@/models/entities/modelling";
import { MAX_MODEL_TAGS } from "@/models/entities/modelling";
import { useT } from "@/i18n/I18nProvider";

function ResultRows() {
  return (
    <ul aria-hidden data-testid="tag-models-skeleton">
      {[0, 1, 2, 3].map((i) => (
        <li key={i} className="flex h-14 items-center gap-3">
          <SkeletonBlock className="size-10 shrink-0 rounded-pill" />
          <div className="flex flex-1 flex-col gap-1.5">
            <SkeletonBlock className="h-3 w-36 rounded-pill" />
            <SkeletonBlock className="h-2.5 w-24 rounded-pill" />
          </div>
        </li>
      ))}
    </ul>
  );
}

function Picker({
  initial,
  onDone,
}: {
  initial: ModelSummary[];
  onDone: (picked: ModelSummary[]) => void;
}) {
  const t = useT();
  const picker = useModelTagPicker(initial);
  return (
    <div data-testid="tag-models" className="flex flex-col gap-3">
      <Input
        kind="search"
        aria-label={t("Search models")}
        placeholder={t("Search models")}
        value={picker.query}
        onChange={(event) => picker.setQuery(event.target.value)}
      />
      {picker.picked.length > 0 ? (
        <ul className="flex flex-wrap gap-2" aria-label={t("Tagged models")}>
          {picker.picked.map((m) => (
            <li key={m.person.username}>
              <Chip
                kind="removable"
                label={m.person.display_name}
                onRemove={() => picker.remove(m.person.username)}
              />
            </li>
          ))}
        </ul>
      ) : null}
      <p className="text-micro text-text-2" data-testid="tag-count">
        {picker.picked.length} {t("of")} {MAX_MODEL_TAGS} {t("tagged")}
      </p>
      <div className="max-h-[320px] overflow-y-auto">
        {picker.searching && picker.results.length === 0 ? (
          <ResultRows />
        ) : picker.failed ? (
          <p role="alert" className="py-6 text-center text-body text-text-2">
            {t("Couldn't search models. Try again.")}
          </p>
        ) : picker.results.length === 0 ? (
          <p className="py-6 text-center text-body text-text-2">
            {t("No models match that search.")}
          </p>
        ) : (
          <ul>
            {picker.results.map((m) => {
              const picked = picker.isPicked(m.person.username);
              const blocked = !picked && picker.full;
              return (
                <li key={m.person.username}>
                  <Pressable
                    type="button"
                    aria-pressed={picked}
                    disabled={blocked}
                    onClick={() => picker.toggle(m)}
                    className={clsx(
                      "flex h-14 w-full cursor-pointer items-center gap-3 rounded-card px-2 text-start transition-colors duration-120 ease-standard motion-reduce:transition-none",
                      "hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent",
                      "disabled:cursor-not-allowed disabled:opacity-40 disabled:hover:bg-transparent",
                    )}
                  >
                    <Avatar
                      size={40}
                      src={m.person.avatar_url}
                      name={m.person.display_name}
                    />
                    <span className="flex min-w-0 flex-1 flex-col">
                      <span className="truncate text-body font-semibold text-text">
                        {m.person.display_name}
                      </span>
                      <span className="truncate text-caption text-text-2">
                        {[m.headline, m.city].filter(Boolean).join(" · ") ||
                          `@${m.person.username}`}
                      </span>
                    </span>
                    {picked ? (
                      <Check size={20} className="text-accent" aria-hidden />
                    ) : null}
                  </Pressable>
                </li>
              );
            })}
          </ul>
        )}
      </div>
      <Button onClick={() => onDone(picker.picked)} data-testid="tag-done">
        {t("Done")}
      </Button>
    </div>
  );
}

export function TagModelsDialog({
  open,
  onOpenChange,
  value,
  onDone,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  value: ModelSummary[];
  onDone: (picked: ModelSummary[]) => void;
}) {
  const t = useT();
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Tag Models")}
      centered
      size="narrow"
    >
      {open ? (
        <Picker
          initial={value}
          onDone={(picked) => {
            onDone(picked);
            onOpenChange(false);
          }}
        />
      ) : null}
    </Sheet>
  );
}

/** The chosen models as removable chips with the button that opens the dialog. */
export function TaggedModelsField({
  value,
  onChange,
  onOpen,
}: {
  value: ModelSummary[];
  onChange: (next: ModelSummary[]) => void;
  onOpen: () => void;
}) {
  const t = useT();
  return (
    <div className="flex flex-col gap-1.5" data-testid="tag-models-field">
      <h2 className="text-micro font-semibold text-text">{t("Tag Models")}</h2>
      <div className="flex flex-wrap items-center gap-2">
        {value.map((m) => (
          <Chip
            key={m.person.username}
            kind="removable"
            label={m.person.display_name}
            onRemove={() =>
              onChange(
                value.filter((x) => x.person.username !== m.person.username),
              )
            }
          />
        ))}
        <Pressable
          type="button"
          onClick={onOpen}
          className="inline-flex h-8 cursor-pointer items-center rounded-pill border border-border bg-bg px-3 text-micro font-semibold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none"
        >
          {value.length === 0 ? t("Add Models") : t("Edit")}
        </Pressable>
      </div>
      <p className="text-micro text-text-2">
        {t("Up to")} {MAX_MODEL_TAGS} {t("models who wore this look.")}
      </p>
    </div>
  );
}
