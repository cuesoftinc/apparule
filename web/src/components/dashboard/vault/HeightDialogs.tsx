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
import { DialogAction } from "./DialogAction";
import { HeightField, UnitSwitch } from "./fields";
import { VaultDialog } from "./VaultDialog";

interface HeightFormProps {
  system: UnitSystem;
  onSystemChange: (system: UnitSystem) => void;
  initialCm: number | null;
  actionLabel: string;
  onSubmit: (cm: number) => void;
  intro?: string;
}

function HeightForm({
  system,
  onSystemChange,
  initialCm,
  actionLabel,
  onSubmit,
  intro,
}: HeightFormProps) {
  const [text, setText] = useState<HeightText>(() =>
    heightTextFromCm(initialCm),
  );
  const [attempted, setAttempted] = useState(false);
  const cm = heightCmFromText(text, system);
  const invalid = cm === null && (attempted || heightTextTouched(text, system));

  const switchSystem = (next: UnitSystem) => {
    // The same physical height reads in the other unit.
    if (cm !== null) setText(heightTextFromCm(cm));
    onSystemChange(next);
  };

  return (
    <form
      className="flex flex-col gap-4 px-6 pb-6 pt-4"
      onSubmit={(e) => {
        e.preventDefault();
        if (cm === null) {
          setAttempted(true);
          return;
        }
        onSubmit(cm);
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
}: {
  open: boolean;
  onBack: () => void;
  onOpenChange: (open: boolean) => void;
  system: UnitSystem;
  onSystemChange: (system: UnitSystem) => void;
  initialCm: number | null;
  onContinue: (cm: number) => void;
}) {
  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      onBack={onBack}
      title="Your Height"
      size="sm"
      testId="height-step-dialog"
    >
      <p className="px-6 pt-1 text-caption text-text-2">Step 1 of 2 · Height</p>
      <HeightForm
        system={system}
        onSystemChange={onSystemChange}
        initialCm={initialCm}
        actionLabel="Continue"
        onSubmit={onContinue}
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
        onSubmit={onSave}
      />
    </VaultDialog>
  );
}
