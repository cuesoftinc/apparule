// /e/{id}: the shared event link; it opens the event. An address that names
// no event is a real 404 here, not a redirect to one.
import { headers } from "next/headers";
import { notFound, redirect } from "next/navigation";
import { missingFor } from "@/models/repositories/visitor-read";

type Props = { params: Promise<{ id: string }> };

export default async function SharedEventPage({ params }: Props) {
  const { id } = await params;
  if (await missingFor(`/events/${encodeURIComponent(id)}`, await headers()))
    notFound();
  redirect(`/dashboard/events/${encodeURIComponent(id)}`);
}
