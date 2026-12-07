// B6 — Profiles (dynamic segment; static siblings win route precedence,
// web-implementation.md §4). The canonical is the public address /{username}.
import type { Metadata } from "next";
import { ProfileView } from "@/components/dashboard/profile/ProfileView";
import { SITE_DESCRIPTION, pageMetadata } from "@/data/seo";
import { profileName } from "@/lib/profile-address";

type Props = { params: Promise<{ username: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const name = profileName((await params).username);
  if (!name) return { title: "Profile — Apparule" };
  return pageMetadata(`/${name}`, `@${name} on Apparule`, SITE_DESCRIPTION);
}

export default async function ProfilePage({ params }: Props) {
  const { username } = await params;
  return <ProfileView username={decodeURIComponent(username)} />;
}
