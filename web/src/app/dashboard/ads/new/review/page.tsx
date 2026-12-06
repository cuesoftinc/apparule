// New campaign · Review and Pay.
import type { Metadata } from "next";
import { ReviewStep } from "@/components/ads/ReviewStep";

export const metadata: Metadata = { title: "New Campaign — Apparule" };

export default function ReviewStepPage() {
  return <ReviewStep />;
}
