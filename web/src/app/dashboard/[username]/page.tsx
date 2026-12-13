// B6 — Profiles (dynamic segment; static siblings win route precedence,
// web-implementation.md §4). The canonical is the shared link /u/{username}.
import type { Metadata } from "next";
import { ProfileView } from "@/components/dashboard/profile/ProfileView";
import { profileName } from "@/lib/profile-address";
import { profileMetadata } from "@/app/u/[username]/profile-metadata";

type Props = { params: Promise<{ username: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const name = profileName((await params).username);
  if (!name) return { title: "Profile — Apparule" };
  return profileMetadata(name, null);
}

export default async function ProfilePage({ params }: Props) {
  const { username } = await params;
  return <ProfileView username={decodeURIComponent(username)} />;
}
