// /reels/{id}: the shared reel link. Signed in it opens the Reels player on
// that Reel; signed out it is the public permalink, which plays the Reel.
import type { Metadata } from "next";
import { headers } from "next/headers";
import { notFound } from "next/navigation";
import type { PageSearchParams } from "@/data/localized-seo";
import { LANG_PARAM, localeFromParam } from "@/i18n/config";
import { postPreviewRepo } from "@/models/repositories/post-preview-repo";
import { FALLBACK_METADATA, postMetadata } from "../../p/[id]/post-metadata";
import { SharedReel } from "./SharedReel";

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
  return post ? postMetadata(id, post, locale, "r") : FALLBACK_METADATA;
}

export default async function SharedReelPage({
  params,
}: Pick<Props, "params">) {
  const { id } = await params;
  if (await postPreviewRepo.missing(id, await headers())) notFound();
  return <SharedReel reelId={id} />;
}
