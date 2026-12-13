// LV1 · /dashboard/live (pages.md D-7 `/app/live`): Runways.
import type { Metadata } from "next";
import { RunwaysScreen } from "@/components/live/RunwaysScreen";

export const metadata: Metadata = { title: "Runways — Apparule" };

export default async function RunwaysPage({
  searchParams,
}: {
  searchParams: Promise<{ show?: string }>;
}) {
  const { show } = await searchParams;
  return <RunwaysScreen initial={show} />;
}
