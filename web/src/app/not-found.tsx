// Branded 404. A page that does not exist is never indexed: the status is
// 404, and the robots meta says so too, whatever the route's own metadata
// (or the layout's index, follow) would have said.
import type { Metadata } from "next";
import { NotFoundView } from "@/components/NotFoundView";

export const metadata: Metadata = {
  robots: { index: false, follow: false },
};

export default function NotFound() {
  return <NotFoundView />;
}
