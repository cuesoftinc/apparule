// /dashboard/studio/clients — the tailor's client book (R21).
import type { Metadata } from "next";
import { ClientBookView } from "@/components/dashboard/studio/clients/ClientBookView";

export const metadata: Metadata = {
  title: "Client Book — Apparule",
};

export default function ClientBookPage() {
  return <ClientBookView />;
}
