// Sketch to 3D (R4): a designer's sketches become 3D garments for Try On.
import type { Metadata } from "next";
import { SketchStudioView } from "@/components/dashboard/studio/SketchStudioView";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export const metadata: Metadata = {
  title: "Sketch to 3D — Apparule",
};

export default function SketchStudioPage() {
  return (
    <CapabilityGate capability="uploads_images">
      <SketchStudioView />
    </CapabilityGate>
  );
}
