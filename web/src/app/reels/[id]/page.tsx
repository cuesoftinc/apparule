// /reels/{id}: the shared reel link; a reel is a post, so it opens its permalink.
import { redirect } from "next/navigation";

type Props = { params: Promise<{ id: string }> };

export default async function SharedReelPage({ params }: Props) {
  const { id } = await params;
  redirect(`/p/${encodeURIComponent(id)}`);
}
