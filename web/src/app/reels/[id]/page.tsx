// /reels/{id}: the shared reel link; a reel is a post, so it opens its
// permalink. An address that names no post is a real 404 here, not a redirect
// to one.
import { headers } from "next/headers";
import { notFound, redirect } from "next/navigation";
import { postPreviewRepo } from "@/models/repositories/post-preview-repo";

type Props = { params: Promise<{ id: string }> };

export default async function SharedReelPage({ params }: Props) {
  const { id } = await params;
  if (await postPreviewRepo.missing(id, await headers())) notFound();
  redirect(`/p/${encodeURIComponent(id)}`);
}
