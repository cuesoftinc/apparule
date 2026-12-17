"use client";

// The body of /e/{id}: the browser moves on to the event inside the app; the link stays for a reader that cannot.
import { useEffect } from "react";
import { useRouter } from "next/navigation";
import { useT } from "@/i18n/I18nProvider";

export function OpenEvent({ id }: { id: string }) {
  const t = useT();
  const router = useRouter();
  const href = `/dashboard/events/${encodeURIComponent(id)}`;
  useEffect(() => {
    router.replace(href);
  }, [router, href]);
  return (
    <a
      href={href}
      className="mt-6 inline-flex h-11 cursor-pointer items-center rounded-full bg-accent px-6 text-on-accent hover:bg-accent-pressed active:bg-accent-pressed active:opacity-90 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
    >
      {t("Open Event")}
    </a>
  );
}
