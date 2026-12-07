"use client";

// Page pieces the Runways, Events and Fashion Weeks pages add beside the
// desktop scaffold (components/dashboard/page-scaffold.tsx), which they use
// unchanged: a page that is only a state (a live that has not started, has
// ended or failed), the title row's action on every width, and the list column of a split page.
import { useRouter } from "next/navigation";
import type { ReactNode } from "react";
import {
  AppPage,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";

/**
 * The title row's one action (Host) on every width: the scaffold's
 * PageHeader draws its actions from 744 only, so this sits over the row's
 * right end instead, inside a `relative` wrapper round the header.
 */
export function HeaderAction({ children }: { children: ReactNode }) {
  return (
    <div className="absolute right-3 top-[26px] flex h-10 items-center md:right-0 md:top-0">
      {children}
    </div>
  );
}

/**
 * The list column of a split page: the whole width under 880, then 320 /
 * 360 / 400 (880 to 1023 / lg / xl) beside the open pane, scrolling inside.
 */
export const SPLIT_LIST =
  "min-[880px]:w-[320px] min-[880px]:shrink-0 min-[880px]:overflow-y-auto lg:w-[360px] xl:w-[400px]";

/**
 * A page that is one state: the title row with the arrow back, then the
 * state centred in the space left, on every width.
 */
export function StatePage({
  title,
  back,
  testId,
  state,
  children,
}: {
  title: string;
  back: { label: string; href: string };
  testId: string;
  state: string;
  children: ReactNode;
}) {
  const router = useRouter();
  return (
    <AppPage>
      <div
        data-testid={testId}
        data-state={state}
        className="flex flex-1 flex-col"
      >
        <PageHeader
          title={title}
          back={{ label: back.label, onBack: () => router.push(back.href) }}
        />
        <PageState>{children}</PageState>
      </div>
    </AppPage>
  );
}
