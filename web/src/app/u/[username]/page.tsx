// /u/{username}: the shared profile link; it opens the profile.
import { notFound, redirect } from "next/navigation";
import { profilePath } from "@/lib/profile-address";

type Props = { params: Promise<{ username: string }> };

export default async function SharedProfilePage({ params }: Props) {
  const { username } = await params;
  const target = profilePath(username);
  if (!target) notFound();
  redirect(target);
}
