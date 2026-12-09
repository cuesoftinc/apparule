// Model discovery (R24).
import type { Metadata } from "next";
import { ModelsScreen } from "@/components/models/ModelsScreen";

export const metadata: Metadata = { title: "Models — Apparule" };

export default function ModelsPage() {
  return <ModelsScreen />;
}
