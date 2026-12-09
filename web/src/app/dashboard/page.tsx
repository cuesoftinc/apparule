// B1 — the feed at the dashboard base (web-implementation.md §4 route map).
// `?story={username}` opens that account's stories (the shared story link).
import type { Metadata } from "next";
import { FeedView } from "@/components/dashboard/feed/FeedView";

export const metadata: Metadata = {
  title: "Home — Apparule",
};

export default async function DashboardHomePage({
  searchParams,
}: {
  searchParams: Promise<{ story?: string | string[] }>;
}) {
  const { story } = await searchParams;
  const username = Array.isArray(story) ? story[0] : story;
  return <FeedView initialStory={username?.trim() || null} />;
}
