"use client";

// Height cards of Figma file A, Web pages 07: the capture step "Your Height"
// (Step 1 of 2) and the vault's "Edit Height". Both take feet and inches or
// centimetres per C68 and hand back canonical cm.
import { useState } from "react";
import {
  heightCmFromText,
  heightTextFromCm,
  heightTextTouched,
  type HeightText,
  type UnitSystem,
} from "@/lib/height";
import { weightKgFromText, weightTextFromKg } from "@/lib/weight";
import { Button } from "@/components/ui/Button";
import { UnitSwitch } from "@/components/ui/UnitSwitch";
import { HeightField, WeightField } from "./fields";
import { useT } from "@/i18n/I18nProvider";
import { Sheet } from "@/components/ui/Sheet";

interface HeightFormProps {
  system: UnitSystem;
  onSystemChange: (system: UnitSystem) => void;
  initialCm: number | null;
  actionLabel: string;
  onSubmit: (cm: number, weightKg: number | null) => void;
  intro?: string;
  /** R38: asks for the optional weight beside the height. */
  withWeight?: boolean;
  /** A designer taking a client's height: the weight line says "their". */
  forClient?: boolean;
  /** The form's vertical padding. */
  padClassName?: string;
}

function HeightForm({
  system,
  onSystemChange,
  initialCm,
  actionLabel,
  onSubmit,
  intro,
  withWeight = false,
  forClient = false,
  padClassName = "pb-2 pt-2",
}: HeightFormProps) {
  const [text, setText] = useState<HeightText>(() =>
    heightTextFromCm(initialCm),
  );
  const [attempted, setAttempted] = useState(false);
  const [weightText, setWeightText] = useState("");
  const cm = heightCmFromText(text, system);
  const invalid = cm === null && (attempted || heightTextTouched(text, system));

  const weightKg = withWeight ? weightKgFromText(weightText, system) : null;
  const weightInvalid =
    withWeight && weightText.trim() !== "" && weightKg === null;

  const switchSystem = (next: UnitSystem) => {
    // The same physical height reads in the other unit.
    if (cm !== null) setText(heightTextFromCm(cm));
    if (weightKg !== null) setWeightText(weightTextFromKg(weightKg, next));
    onSystemChange(next);
  };

  return (
    <form
      className={`flex flex-col gap-4 px-page ${padClassName}`}
      onSubmit={(e) => {
        e.preventDefault();
        if (cm === null || weightInvalid) {
          setAttempted(true);
          return;
        }
        onSubmit(cm, weightKg);
      }}
    >
      {intro ? <p className="text-body text-text-2">{intro}</p> : null}
      <UnitSwitch system={system} onChange={switchSystem} />
      <HeightField
        system={system}
        text={text}
        onTextChange={setText}
        invalid={invalid}
      />
      {withWeight ? (
        <WeightField
          forClient={forClient}
          system={system}
          text={weightText}
          onTextChange={setWeightText}
          invalid={weightInvalid}
        />
      ) : null}
      <Button kind="primary" type="submit" className="w-full">
        {actionLabel}
      </Button>
    </form>
  );
}

export function HeightStepDialog({
  open,
  onBack,
  onOpenChange,
  system,
  onSystemChange,
  initialCm,
  onContinue,
  who,
}: {
  /** The client's name when a designer takes the height for them. */
  who?: string;
  open: boolean;
  onBack: () => void;
  onOpenChange: (open: boolean) => void;
  system: UnitSystem;
  onSystemChange: (system: UnitSystem) => void;
  initialCm: number | null;
  onContinue: (cm: number, weightKg: number | null) => void;
}) {
  const t = useT();
  return (
    <Sheet
      centered
      bare
      open={open}
      onOpenChange={onOpenChange}
      onBack={onBack}
      title={who ? t("{who}’s Height", { who: who }) : t("Your Height")}
      size="narrow"
      testId="height-step-dialog"
    >
      <p className="px-page pt-1 text-caption text-text-2">
        {t("Step 1 of 2 · Height")}
      </p>
      <HeightForm
        system={system}
        onSystemChange={onSystemChange}
        initialCm={initialCm}
        actionLabel={t("Continue")}
        onSubmit={onContinue}
        withWeight
        forClient={Boolean(who)}
        intro={
          who
            ? t(
                "Height turns their photos’ pixels into real measurements — it’s collected once per capture and frozen into the session.",
              )
            : t(
                "Height turns your photos’ pixels into real measurements — it’s collected once per capture and frozen into the session.",
              )
        }
      />
    </Sheet>
  );
}

export function EditHeightDialog({
  open,
  onOpenChange,
  system,
  onSystemChange,
  initialCm,
  onSave,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  system: UnitSystem;
  onSystemChange: (system: UnitSystem) => void;
  initialCm: number | null;
  onSave: (cm: number) => void;
}) {
  const t = useT();
  return (
    <Sheet
      centered
      bare
      open={open}
      onOpenChange={onOpenChange}
      title={t("Edit Height")}
      size="narrow"
      testId="edit-height-dialog"
    >
      <HeightForm
        system={system}
        onSystemChange={onSystemChange}
        initialCm={initialCm}
        actionLabel={t("Save Height")}
        onSubmit={(cm) => onSave(cm)}
        padClassName="py-4"
      />
    </Sheet>
  );
}
