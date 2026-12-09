// /dashboard/designers/{username}/press-kit: a designer's press kit.
import type { Metadata } from "next";
import { PressKitScreen } from "@/components/trade/PressKitScreen";

export const metadata: Metadata = { title: "Press Kit — Apparule" };

export default async function Page({
  params,
}: {
  params: Promise<{ username: string }>;
}) {
  const { username } = await params;
  return (
    <PressKitScreen
      key={username}
      target={{ kind: "designer", username: decodeURIComponent(username) }}
    />
  );
}
