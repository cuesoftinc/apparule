// /dashboard/designers/{username}/wholesale: a designer's collection for buyers.
import type { Metadata } from "next";
import { CollectionScreen } from "@/components/trade/CollectionScreen";

export const metadata: Metadata = { title: "Wholesale — Apparule" };

export default async function CollectionPage({
  params,
}: {
  params: Promise<{ username: string }>;
}) {
  const { username } = await params;
  return (
    <CollectionScreen key={username} username={decodeURIComponent(username)} />
  );
}
