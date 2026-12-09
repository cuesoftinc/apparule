"use client";

// An uncaught render error inside the dashboard: the rail stays and the
// Error State sits in the content area, with Try Again.
import { AppPage, PageState } from "@/components/dashboard/page-scaffold";
import { ErrorState } from "@/components/ui/ErrorState";

export default function DashboardError({
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  return (
    <AppPage>
      <PageState>
        <ErrorState
          title="Something went wrong"
          body="An unexpected error interrupted this screen — your data is safe."
          onRetry={reset}
        />
      </PageState>
    </AppPage>
  );
}
