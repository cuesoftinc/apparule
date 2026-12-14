// /u/{username}: the shared profile link (the apps' Share Profile). It reads
// for a visitor with no session, and its link preview comes from the profile,
// so a shared link shows the person; a signed-in reader gets the full profile.
import type { Metadata } from "next";
import { headers } from "next/headers";
import { notFound } from "next/navigation";
import { profileName } from "@/lib/profile-address";
import { profilePreviewRepo } from "@/models/repositories/profile-preview-repo";
import { SharedProfile } from "./SharedProfile";
import { profileMetadata } from "./profile-metadata";

type Props = { params: Promise<{ username: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const name = profileName((await params).username);
  if (!name) return { title: "Profile — Apparule" };
  return profileMetadata(
    name,
    await profilePreviewRepo.get(name, await headers()),
  );
}

export default async function SharedProfilePage({ params }: Props) {
  const name = profileName((await params).username);
  if (!name) notFound();
  // Nobody by that name, for a visitor and for the caller: a real 404 status, not a 200 page that says so.
  if (await profilePreviewRepo.missing(name, await headers())) notFound();
  return <SharedProfile username={name} />;
}
