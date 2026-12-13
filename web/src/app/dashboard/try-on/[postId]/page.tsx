// Try On (R11): the shopper's own 3D body wearing a post's garment.
import type { Metadata } from "next";
import { TryOnView } from "@/components/dashboard/try-on/TryOnView";

export const metadata: Metadata = {
  title: "Try On — Apparule",
};

export default async function TryOnPage({
  params,
}: {
  params: Promise<{ postId: string }>;
}) {
  const { postId } = await params;
  return <TryOnView postId={postId} />;
}
