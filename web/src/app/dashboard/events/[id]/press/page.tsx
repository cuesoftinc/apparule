// /dashboard/events/{id}/press: ask for a press pass, or answer the requests.
import type { Metadata } from "next";
import { EventPressScreen } from "@/components/trade/EventPressScreen";
import { AppPage } from "@/components/dashboard/page-scaffold";

export const metadata: Metadata = { title: "Press Accreditation — Apparule" };

export default async function EventPressPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return (
    <AppPage>
      <EventPressScreen key={id} id={decodeURIComponent(id)} />
    </AppPage>
  );
}
