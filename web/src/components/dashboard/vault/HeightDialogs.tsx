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
import { weightKgFromText, WEIGHT_MAX_KG, WEIGHT_MIN_KG } from "@/lib/weight";
import { DialogAction } from "./DialogAction";
import { HeightField, UnderlineField, UnitSwitch } from "./fields";
import { VaultDialog } from "./VaultDialog";

interface HeightFormProps {
  system: UnitSystem;
  onSystemChange: (system: UnitSystem) => void;
  initialCm: number | null;
  actionLabel: string;
  onSubmit: (cm: number, weightKg?: number | null) => void;
  intro?: string;
  /** R38: an optional weight beside the height, for a capture on a client's behalf. */
  withWeight?: boolean;
}

function HeightForm({
  system,
  onSystemChange,
  initialCm,
  actionLabel,
  onSubmit,
  intro,
  withWeight = false,
}: HeightFormProps) {
  const [text, setText] = useState<HeightText>(() =>
    heightTextFromCm(initialCm),
  );
  const [weight, setWeight] = useState("");
  const [attempted, setAttempted] = useState(false);
  const weightKg = weightKgFromText(weight, system);
  const weightInvalid = withWeight && weight.trim() !== "" && weightKg === null;
  const cm = heightCmFromText(text, system);
  const invalid = cm === null && (attempted || heightTextTouched(text, system));

  const switchSystem = (next: UnitSystem) => {
    // The same physical height reads in the other unit.
    if (cm !== null) setText(heightTextFromCm(cm));
    onSystemChange(next);
  };

  return (
    <form
      className="flex flex-col gap-4 px-4 pb-2 pt-2"
      onSubmit={(e) => {
        e.preventDefault();
        if (cm === null || weightInvalid) {
          setAttempted(true);
          return;
        }
        if (withWeight) onSubmit(cm, weightKg);
        else onSubmit(cm);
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
        <div className="flex flex-col gap-1">
          <UnderlineField
            label="Weight (optional)"
            unit={system === "metric" ? "kg" : "lb"}
            value={weight}
            onChange={setWeight}
            invalid={weightInvalid && attempted}
            inputMode="numeric"
            testId="weight-field"
          />
          <p
            className={
              weightInvalid
                ? "text-caption text-error"
                : "text-caption text-text-2"
            }
          >
            {weightInvalid
              ? `Weight is ${WEIGHT_MIN_KG} to ${WEIGHT_MAX_KG} kg.`
              : "Without weight the result is a little less accurate."}
          </p>
        </div>
      ) : null}
      <DialogAction kind="primary" type="submit" size="lg" className="w-full">
        {actionLabel}
      </DialogAction>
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
  withWeight = false,
  who,
}: {
  open: boolean;
  onBack: () => void;
  onOpenChange: (open: boolean) => void;
  system: UnitSystem;
  onSystemChange: (system: UnitSystem) => void;
  initialCm: number | null;
  onContinue: (cm: number, weightKg?: number | null) => void;
  withWeight?: boolean;
  /** Whose height it is when a designer takes it for a client. */
  who?: string;
}) {
  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      onBack={onBack}
      title={who ? `${who}’s Height` : "Your Height"}
      size="sm"
      testId="height-step-dialog"
    >
      <p className="px-4 pt-1 text-caption text-text-2">Step 1 of 2 · Height</p>
      <HeightForm
        system={system}
        onSystemChange={onSystemChange}
        initialCm={initialCm}
        actionLabel="Continue"
        onSubmit={onContinue}
        withWeight={withWeight}
        intro="Height turns your photos’ pixels into real measurements — it’s collected once per capture and frozen into the session."
      />
    </VaultDialog>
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
  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      title="Edit Height"
      size="sm"
      testId="edit-height-dialog"
    >
      <HeightForm
        system={system}
        onSystemChange={onSystemChange}
        initialCm={initialCm}
        actionLabel="Save Height"
        onSubmit={(cm) => onSave(cm)}
      />
    </VaultDialog>
  );
}
