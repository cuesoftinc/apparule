// /og/{kind}/{id}: the link card of one public profile (u), look (p), Reel (r) or event (e), 1200x630. The page's
// og:image and twitter:image name this address, so the picture is read fresh with no session each time it is asked
// (post media addresses are signed and expire, so they never sit in a tag). An address that names nothing public is
// a 404; one that cannot be read right now answers the site's own card.
import { headers } from "next/headers";
import { NextResponse } from "next/server";
import { isOpenSourceEdition } from "@/lib/edition";
import { renderCard, type CardContent } from "@/lib/og/card";
import { profileName } from "@/lib/profile-address";
import { absoluteUrl } from "@/lib/site";
import { publicAsset } from "@/lib/public-asset";
import { eventPreviewRepo } from "@/models/repositories/event-preview-repo";
import { postPreviewRepo } from "@/models/repositories/post-preview-repo";
import { profilePreviewRepo } from "@/models/repositories/profile-preview-repo";
import type { CallerHeaders } from "@/models/repositories/visitor-read";

type Params = { params: Promise<{ kind: string; id: string }> };

const KINDS = ["u", "p", "r", "e"] as const;
type Kind = (typeof KINDS)[number];

async function contentOf(
  kind: Kind,
  id: string,
  caller: CallerHeaders,
): Promise<CardContent | null> {
  if (kind === "u") {
    const p = await profilePreviewRepo.get(id, caller);
    if (!p) return null;
    return {
      label: "On Apparule",
      title: p.displayName,
      line: p.bio ? `@${p.username} · ${p.bio}` : `@${p.username}`,
      imageUrl: p.avatarUrl,
      round: true,
    };
  }
  if (kind === "e") {
    const e = await eventPreviewRepo.get(id, caller);
    if (!e) return null;
    const when = new Date(e.starts_at).toLocaleDateString("en-GB", {
      day: "numeric",
      month: "long",
      year: "numeric",
      timeZone: e.timezone || "UTC",
    });
    const where = e.online
      ? "Online"
      : [e.venue?.name, e.venue?.city].filter(Boolean).join(", ");
    return {
      label: "Event",
      title: e.title,
      line: where ? `${when} · ${where}` : when,
      imageUrl: e.cover_url,
    };
  }
  const post = await postPreviewRepo.get(id, caller);
  if (!post) return null;
  const name = post.designer.display_name?.trim() || post.designer.username;
  return {
    label: kind === "r" ? "Reel" : "Look",
    title: name,
    line: post.caption,
    imageUrl: post.media?.[0]?.url || post.playback?.poster_url,
  };
}

async function missing(
  kind: Kind,
  id: string,
  caller: CallerHeaders,
): Promise<boolean> {
  if (kind === "u")
    return !profileName(id) || (await profilePreviewRepo.missing(id, caller));
  if (kind === "e") return eventPreviewRepo.missing(id, caller);
  return postPreviewRepo.missing(id, caller);
}

/** The open-source edition's cards are never indexed (src/proxy.ts keeps its profile, look, Reel and event pages out too). */
function marked(res: Response): Response {
  if (!isOpenSourceEdition()) return res;
  const out = new Response(res.body, res);
  out.headers.set("X-Robots-Tag", "noindex, nofollow");
  return out;
}

export async function GET(_request: Request, { params }: Params) {
  return marked(await card(params));
}

async function card(params: Params["params"]): Promise<Response> {
  const { kind, id: raw } = await params;
  if (!(KINDS as readonly string[]).includes(kind))
    return new NextResponse(null, { status: 404 });
  const id = decodeURIComponent(raw);
  const caller = await headers();
  const content = await contentOf(kind as Kind, id, caller);
  if (content) return renderCard(content);
  if (await missing(kind as Kind, id, caller))
    return new NextResponse(null, { status: 404 });
  return NextResponse.redirect(absoluteUrl(publicAsset("/og-image.png")), 307);
}
