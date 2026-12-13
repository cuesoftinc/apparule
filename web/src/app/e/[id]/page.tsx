// /e/{id}: the shared event link; it opens the event.
import { redirect } from "next/navigation";

type Props = { params: Promise<{ id: string }> };

export default async function SharedEventPage({ params }: Props) {
  const { id } = await params;
  redirect(`/dashboard/events/${encodeURIComponent(id)}`);
}
