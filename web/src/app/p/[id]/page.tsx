// /p/{post_id} — public post permalink (web-implementation.md §4 route map).
// The page reads for a visitor with no session, and its link preview comes
// from the post, so a shared link shows the look.
import type { Metadata } from "next";
import { headers } from "next/headers";
import type { PageSearchParams } from "@/data/localized-seo";
import { LANG_PARAM, localeFromParam } from "@/i18n/config";
import { postPreviewRepo } from "@/models/repositories/post-preview-repo";
import { PostPermalink } from "./PostPermalink";
import { FALLBACK_METADATA, postMetadata } from "./post-metadata";

type Props = {
  params: Promise<{ id: string }>;
  searchParams: PageSearchParams;
};

export async function generateMetadata({
  params,
  searchParams,
}: Props): Promise<Metadata> {
  const { id } = await params;
  const locale = localeFromParam((await searchParams)[LANG_PARAM]);
  const post = await postPreviewRepo.get(id, await headers());
  return post ? postMetadata(id, post, locale) : FALLBACK_METADATA;
}

export default async function PostPermalinkPage({
  params,
}: Pick<Props, "params">) {
  const { id } = await params;
  return <PostPermalink postId={id} />;
}
