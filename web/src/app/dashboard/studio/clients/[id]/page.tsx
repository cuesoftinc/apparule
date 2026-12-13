// /dashboard/studio/clients/{id} — one client of the book (R21).
import type { Metadata } from "next";
import { ClientDetailView } from "@/components/dashboard/studio/clients/ClientDetailView";

export const metadata: Metadata = {
  title: "Client — Apparule",
};

export default async function ClientPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <ClientDetailView clientId={id} />;
}
