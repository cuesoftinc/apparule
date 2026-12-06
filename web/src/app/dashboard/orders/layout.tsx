// Orders segment layout: the list beside every open pane (Figma Web 06).
import { OrdersFrame } from "@/components/dashboard/orders/OrdersFrame";

export default function OrdersLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return <OrdersFrame>{children}</OrdersFrame>;
}
