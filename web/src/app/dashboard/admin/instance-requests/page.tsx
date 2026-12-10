// Staff queue of cloud instance requests: status actions behind the admin guard (APP-002).
import type { Metadata } from "next";
import { InstanceRequestsView } from "@/components/dashboard/admin/InstanceRequestsView";

export const metadata: Metadata = {
  title: "Instance Requests — Apparule",
};

export default function InstanceRequestsPage() {
  return <InstanceRequestsView />;
}
