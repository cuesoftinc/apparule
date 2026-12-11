import { redirect } from "next/navigation";

// /dashboard/discover opens Explore, never a profile named discover.
export default function DiscoverPage(): never {
  redirect("/dashboard/explore");
}
