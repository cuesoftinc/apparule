import { redirect } from "next/navigation";

export default async function NewCampaignPage({
  searchParams,
}: {
  searchParams: Promise<{ copy?: string; edit?: string }>;
}) {
  const { copy, edit } = await searchParams;
  const query = new URLSearchParams();
  if (copy) query.set("copy", copy);
  if (edit) query.set("edit", edit);
  const text = query.toString();
  redirect(`/dashboard/ads/new/creative${text ? `?${text}` : ""}`);
}
