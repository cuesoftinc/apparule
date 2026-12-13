// R6 and R13: the Measure tab, the home of the measurement vault. A capture
// started by Try On or Order passes ?next= and comes back there once saved.
import type { Metadata } from "next";
import { VaultView } from "@/components/dashboard/vault/VaultView";

export const metadata: Metadata = {
  title: "Measure — Apparule",
};

export default async function MeasurePage({
  searchParams,
}: {
  searchParams: Promise<{ capture?: string; next?: string }>;
}) {
  const { capture, next } = await searchParams;
  return (
    <VaultView
      mode="measure"
      initialSheet={capture ? "options" : null}
      returnTo={next ?? null}
    />
  );
}
