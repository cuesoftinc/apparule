// /{username}: the profile address the Settings helper shows. It opens the
// profile at /dashboard/{username}; a reserved or impossible name is a 404.
// Static siblings (/dashboard, /docs, /signin, /p) win route precedence.
import { notFound, redirect } from "next/navigation";
import { profilePath } from "@/lib/profile-address";

type Props = { params: Promise<{ username: string }> };

export default async function ProfileAddressPage({ params }: Props) {
  const { username } = await params;
  const target = profilePath(username);
  if (!target) notFound();
  redirect(target);
}
