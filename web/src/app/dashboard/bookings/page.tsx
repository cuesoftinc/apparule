// Bookings inbox (R24): requests to a model and requests made.
import type { Metadata } from "next";
import { BookingsScreen } from "@/components/models/BookingsScreen";

export const metadata: Metadata = { title: "Bookings — Apparule" };

export default function BookingsPage() {
  return <BookingsScreen />;
}
