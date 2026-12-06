// Under Review — where a held post stands, for its owner (Figma Web 12).
import type { Metadata } from "next";
import { UnderReviewView } from "@/components/dashboard/safety/UnderReviewView";

export const metadata: Metadata = {
  title: "Under Review — Apparule",
};

export default async function UnderReviewPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <UnderReviewView postId={id} />;
}
