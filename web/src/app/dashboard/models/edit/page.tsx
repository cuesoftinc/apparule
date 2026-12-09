// The signed-in model's own portfolio editor (R24).
import type { Metadata } from "next";
import { ModelEditorScreen } from "@/components/models/ModelEditorScreen";

export const metadata: Metadata = { title: "My portfolio — Apparule" };

export default function ModelEditPage() {
  return <ModelEditorScreen />;
}
