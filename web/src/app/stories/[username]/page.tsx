// /stories/{username}: the shared story link; stories play over the feed.
import { redirect } from "next/navigation";

type Props = { params: Promise<{ username: string }> };

export default async function SharedStoryPage({ params }: Props) {
  const { username } = await params;
  redirect(
    `/dashboard?story=${encodeURIComponent(decodeURIComponent(username))}`,
  );
}
