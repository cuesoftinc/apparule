// A page that does not exist, inside the dashboard: the rail stays and the
// page state (the scaffold's recipe) sits in the content area.
import { Compass } from "lucide-react";
import { AppHomeLink } from "@/components/auth/AppHomeLink";
import { AppPage, PageState } from "@/components/dashboard/page-scaffold";

export default function DashboardNotFound() {
  return (
    <AppPage>
      <PageState>
        <div
          data-testid="not-found"
          className="flex flex-col items-center gap-2 px-8 py-12 text-center"
        >
          <span className="mb-1 grid size-[60px] place-items-center rounded-pill bg-raised text-text-2">
            <Compass size={24} aria-hidden />
          </span>
          <h1 className="font-display text-body-lg font-semibold text-text">
            This page doesn&apos;t exist
          </h1>
          <p className="max-w-sm text-body text-text-2">
            The link may be old, or the outfit may have been taken down.
          </p>
          <AppHomeLink className="mt-2 inline-flex h-12 items-center justify-center whitespace-nowrap rounded-card bg-accent px-4 text-[15px] font-bold text-on-accent transition-[background-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:scale-[0.98] active:bg-accent-pressed motion-reduce:transition-none motion-reduce:active:scale-100">
            Back to Apparule
          </AppHomeLink>
        </div>
      </PageState>
    </AppPage>
  );
}
