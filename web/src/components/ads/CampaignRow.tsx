"use client";

// Campaign Row (Figma): the creative's thumbnail, the campaign name, its
// status badge with spend or start, and a chevron.
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import { ChevronRight, ImageOff } from "lucide-react";
import type { AdCampaign } from "@/models/entities/ads";
import { AdsStatusBadge } from "./AdsStatusBadge";
import { campaignMeta } from "./ads-format";

export function CampaignThumb({
  src,
  alt,
  className,
}: {
  src?: string;
  alt: string;
  className?: string;
}) {
  return (
    <span
      className={clsx(
        "relative block size-[54px] shrink-0 overflow-hidden rounded-card bg-raised",
        className,
      )}
    >
      {src ? (
        <Image
          src={src}
          alt={alt}
          fill
          sizes="54px"
          className="object-cover"
        />
      ) : (
        <span className="absolute inset-0 grid place-items-center text-text-2">
          <ImageOff size={20} aria-hidden />
        </span>
      )}
    </span>
  );
}

export function CampaignRow({
  campaign,
  href,
  selected = false,
  metaOverride,
  className,
}: {
  campaign: AdCampaign;
  href: string;
  selected?: boolean;
  metaOverride?: string;
  className?: string;
}) {
  return (
    <Link
      href={href}
      aria-current={selected ? "true" : undefined}
      data-testid="campaign-row"
      className={clsx(
        "group flex cursor-pointer items-center gap-3.5 rounded-card py-2 pl-3 pr-2",
        "transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
        selected && "bg-raised",
        className,
      )}
    >
      <CampaignThumb src={campaign.creative.media_url} alt="" />
      <span className="flex min-w-0 flex-1 flex-col gap-1">
        <span className="truncate text-body-lg font-semibold text-text">
          {campaign.name}
        </span>
        <span className="flex min-w-0 items-center gap-2">
          <AdsStatusBadge status={campaign.status} />
          <span className="truncate text-caption text-text-2">
            {metaOverride ?? campaignMeta(campaign)}
          </span>
        </span>
      </span>
      <ChevronRight size={20} className="shrink-0 text-text-2" aria-hidden />
    </Link>
  );
}
