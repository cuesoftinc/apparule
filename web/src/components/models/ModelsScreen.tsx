"use client";

// Models discovery (R24): a search over a grid of model tiles, one 3:4 shape
// at every width, linked from Explore. Models who turned bookings off are
// listed and flagged; minors never appear.
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { Users } from "@/components/icons";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
  PageToolbar,
} from "@/components/dashboard/page-scaffold";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { Input } from "@/components/ui/Input";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { useModels } from "@/controllers/use-models";
import { useRoles } from "@/controllers/use-roles";
import { ModelTile, MODEL_GRID, ModelGridSkeleton } from "./model-parts";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const ACTION =
  "inline-flex h-10 cursor-pointer items-center rounded-card px-3 text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none";

export function ModelsScreen() {
  const t = useT();
  const router = useRouter();
  const [query, setQuery] = useState("");
  const { state, reload, more } = useModels(query);
  const { isModel } = useRoles();
  const searching = query.trim() !== "";

  return (
    <AppPage>
      <PageHeader
        title={t("Models")}
        phoneBack={{
          label: N_("Back to Explore"),
          onBack: () => router.push("/dashboard/explore"),
        }}
        back={{
          label: N_("Back to Explore"),
          onBack: () => router.push("/dashboard/explore"),
        }}
        actions={
          <div className="-me-3 flex items-center gap-2">
            <Link href="/dashboard/bookings" className={ACTION}>
              {t("Bookings")}
            </Link>
            <Link
              href={
                isModel ? "/dashboard/models/edit" : "/dashboard/settings/roles"
              }
              className={ACTION}
            >
              {isModel ? t("My Portfolio") : t("Become a Model")}
            </Link>
          </div>
        }
      />
      <PageToolbar className="px-page pt-2 md:px-0 md:pt-0">
        <Input
          kind="search"
          aria-label={t("Search models")}
          placeholder={t("Search models by name, city or style")}
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          className="w-full"
        />
      </PageToolbar>
      {state.status === "loading" ? (
        <PageBody className="mt-3 md:mt-6">
          <div data-testid="models" data-state="loading">
            <ModelGridSkeleton />
          </div>
        </PageBody>
      ) : state.status === "ready" && state.data.length > 0 ? (
        <PageBody className="mt-3 md:mt-6">
          <ul
            data-testid="models"
            data-state="ready"
            aria-label={t("Models")}
            className={MODEL_GRID}
          >
            {state.data.map((model) => (
              <li key={model.person.username}>
                <ModelTile model={model} />
              </li>
            ))}
          </ul>
          <PagedFooter
            hasMore={more.hasMore}
            loading={more.loadingMore}
            failed={more.loadMoreFailed}
            onLoadMore={more.loadMore}
            count={state.data.length}
            skeleton={<ModelGridSkeleton count={5} />}
            testId="models-footer"
          />
        </PageBody>
      ) : state.status === "ready" ? (
        <PageState>
          <div data-testid="models" data-state="empty">
            <EmptyState
              context="profile"
              icon={Users}
              title={
                searching
                  ? t("No models match that search")
                  : t("No models yet")
              }
              line={
                searching
                  ? t("Try a name, a city or a different word.")
                  : t("Models who turn on their portfolio show up here.")
              }
            />
          </div>
        </PageState>
      ) : (
        <PageState>
          <div data-testid="models" data-state="error">
            <ErrorState
              title={t("Couldn't load models")}
              onRetry={reload}
              master
            />
          </div>
        </PageState>
      )}
    </AppPage>
  );
}
