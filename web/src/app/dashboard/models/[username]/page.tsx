// One model's portfolio profile (R24).
import type { Metadata } from "next";
import { ModelProfileScreen } from "@/components/models/ModelProfileScreen";

export const metadata: Metadata = { title: "Model — Apparule" };

export default async function ModelPage({
  params,
}: {
  params: Promise<{ username: string }>;
}) {
  const { username } = await params;
  return <ModelProfileScreen username={decodeURIComponent(username)} />;
}
