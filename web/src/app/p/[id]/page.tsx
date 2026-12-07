// /p/{post_id} — public post permalink (web-implementation.md §4 route map).
// The page reads for a visitor with no session, and its link preview comes
// from the post, so a shared link shows the look.
import type { Metadata } from "next";
import { headers } from "next/headers";
import { postPreviewRepo } from "@/models/repositories/post-preview-repo";
import { PostPermalink } from "./PostPermalink";
import { FALLBACK_METADATA, postMetadata } from "./post-metadata";

type Props = { params: Promise<{ id: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { id } = await params;
  const post = await postPreviewRepo.get(id, await headers());
  return post ? postMetadata(id, post) : FALLBACK_METADATA;
}

export default async function PostPermalinkPage({ params }: Props) {
  const { id } = await params;
  return <PostPermalink postId={id} />;
}
