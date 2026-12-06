// LV10 · /dashboard/fashion-weeks/{slug}: the weeks with one week open.
import type { Metadata } from "next";
import { FashionWeeksScreen } from "@/components/live/FashionWeeksScreen";

export const metadata: Metadata = { title: "Fashion Week — Apparule" };

export default async function FashionWeekPage({
  params,
}: {
  params: Promise<{ slug: string }>;
}) {
  const { slug } = await params;
  return <FashionWeeksScreen selectedSlug={decodeURIComponent(slug)} />;
}
