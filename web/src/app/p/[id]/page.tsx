// /p/{post_id} — public post permalink (web-implementation.md §4 route map).
// The page reads for a visitor with no session, and its link preview comes
// from the post, so a shared link shows the look.
import type { Metadata } from "next";
import { headers } from "next/headers";
import { notFound } from "next/navigation";
import type { PageSearchParams } from "@/data/localized-seo";
import { LANG_PARAM, localeFromParam } from "@/i18n/config";
import {
  isPostId,
  postPreviewRepo,
} from "@/models/repositories/post-preview-repo";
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
  // An address that cannot be a post, or one the API knows nothing of for a visitor and for the caller, is a
  // real 404; one a signed-in caller may read (their own private post) still draws, since the caller's own
  // session is asked too.
  if (!isPostId(id) || (await postPreviewRepo.missing(id, await headers())))
    notFound();
  return <PostPermalink postId={id} />;
}
