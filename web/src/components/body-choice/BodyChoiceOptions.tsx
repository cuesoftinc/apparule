"use client";

// The three bodies an account can choose (R118), as the age step's choice
// cards with a small silhouette each: Woman, Man and the unisex body.
import clsx from "clsx";
import { BodySilhouette } from "./BodySilhouette";
import { ChoiceCard } from "@/components/parent-consent/ChoiceCard";
import type { BodyChoice } from "@/models/entities/account";
import { useT } from "@/i18n/I18nProvider";

export function BodyChoiceOptions({
  selected,
  onChange,
  disabled,
  choices,
}: {
  /** Null before anything is chosen (onboarding). */
  selected: BodyChoice | null;
  onChange: (choice: BodyChoice) => void;
  disabled?: boolean;
  /** The cards shown; all three by default (the Measure portrait asks Woman or Man). */
  choices?: readonly BodyChoice[];
}) {
  const t = useT();
  const options: { value: BodyChoice; title: string; detail: string }[] = [
    {
      value: "women",
      title: t("bodyChoiceWomen"),
      detail: t("bodyChoiceWomenDetail"),
    },
    {
      value: "men",
      title: t("bodyChoiceMen"),
      detail: t("bodyChoiceMenDetail"),
    },
    {
      value: "neutral",
      title: t("Unisex"),
      detail: t("bodyChoiceNeutralDetail"),
    },
  ];
  return (
    <div
      role="radiogroup"
      aria-label={t("bodyChoiceEyebrow")}
      aria-disabled={disabled || undefined}
      className={clsx(
        "flex flex-col gap-2",
        disabled && "pointer-events-none opacity-60",
      )}
    >
      {options
        .filter((option) => !choices || choices.includes(option.value))
        .map((option) => (
          <ChoiceCard
            key={option.value}
            title={option.title}
            detail={option.detail}
            selected={selected === option.value}
            leading={
              <span className="grid h-16 w-10 shrink-0 place-items-center">
                <BodySilhouette
                  choice={option.value}
                  className={
                    selected === option.value ? "text-accent" : "text-text-2"
                  }
                />
              </span>
            }
            onSelect={() => onChange(option.value)}
          />
        ))}
    </div>
  );
}
