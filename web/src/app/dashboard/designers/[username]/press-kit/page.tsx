// /dashboard/designers/{username}/press-kit: a designer's press kit.
import type { Metadata } from "next";
import { PressKitScreen } from "@/components/trade/PressKitScreen";
import { AppPage } from "@/components/dashboard/page-scaffold";

export const metadata: Metadata = { title: "Press Kit — Apparule" };

export default async function Page({
  params,
}: {
  params: Promise<{ username: string }>;
}) {
  const { username } = await params;
  return (
    <AppPage>
      <PressKitScreen
        key={username}
        target={{ kind: "designer", username: decodeURIComponent(username) }}
      />
    </AppPage>
  );
}
