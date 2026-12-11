"use client";

// The tailor's client book (R21): every client with when they were last
// measured, searched by name or contact and sorted four ways. A designer
// adds a client here and opens one to measure them or ask them to share.
import { useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { Plus, UserRound } from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import { useClientList } from "@/controllers/use-client-book";
import type { ClientSort } from "@/models/entities/client-book";
import { clientsRepo } from "@/models/repositories/clients-repo";
import { Button } from "@/components/ui/Button";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { Input } from "@/components/ui/Input";
import { Select } from "@/components/ui/Select";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
  PageToolbar,
} from "../../page-scaffold";
import { ClientFormDialog } from "./ClientFormDialog";
import { ClientRow, ClientRowsSkeleton } from "./ClientRow";
import { SORT_OPTIONS } from "./client-book-data";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export function ClientBookView() {
  const t = useT();
  const router = useRouter();
  const { account, status } = useAuth();
  const list = useClientList();
  const [adding, setAdding] = useState(false);
  // The next page loads as the end of the list scrolls into view; Show More
  // stays for a keyboard and for a page that failed.
  const sentinel = useRef<HTMLDivElement>(null);
  const { hasMore, loadingMore, loadMoreFailed, loadMore } = list;
  useEffect(() => {
    const el = sentinel.current;
    if (!el || !hasMore || loadingMore || loadMoreFailed) return;
    if (typeof IntersectionObserver === "undefined") return;
    const io = new IntersectionObserver((entries) => {
      if (entries.some((e) => e.isIntersecting)) loadMore();
    });
    io.observe(el);
    return () => io.disconnect();
  }, [hasMore, loadingMore, loadMoreFailed, loadMore, list.items.length]);
  const back = {
    label: N_("Back"),
    onBack: () => router.push("/dashboard/studio"),
  };
  const addButton = (
    <Button
      kind="primary"
      size="sm"
      onClick={() => setAdding(true)}
      data-testid="add-client"
    >
      <Plus size={16} aria-hidden /> {t("Add Client")}
    </Button>
  );

  const dialog = adding ? (
    <ClientFormDialog
      open
      onOpenChange={setAdding}
      title={t("Add Client")}
      actionLabel={t("Add Client")}
      onSave={async (input) => {
        const created = await clientsRepo.create(input);
        router.push(`/dashboard/studio/clients/${created.id}`);
      }}
    />
  ) : null;

  if (status !== "loading" && account && !account.designer.enabled) {
    return (
      <AppPage className="px-page">
        <PageHeader title={t("Client Book")} back={back} />
        <PageState>
          <EmptyState
            context="profile"
            title={t("Designers only")}
            line={t("Become a designer to keep a client book.")}
            ctaLabel={t("Become a Designer")}
            onCta={() => router.push("/dashboard/settings/designer")}
          />
        </PageState>
      </AppPage>
    );
  }

  return (
    <AppPage>
      <PageHeader title={t("Client Book")} back={back} actions={addButton} />
      <PageToolbar className="gap-3 px-page md:px-0">
        <div className="flex w-full flex-col gap-3 md:flex-row md:items-center">
          <Input
            kind="search"
            aria-label={t("Search clients")}
            placeholder={t("Search by name or contact")}
            value={list.query}
            onChange={(e) => list.setQuery(e.target.value)}
            className="md:w-[320px]"
          />
          <div className="flex items-center gap-3">
            <Select
              aria-label={t("Sort clients")}
              options={SORT_OPTIONS}
              value={list.sort}
              onValueChange={(v) => list.setSort(v as ClientSort)}
              className="min-w-[200px] flex-1 md:flex-none"
            />
            <span className="md:hidden">{addButton}</span>
          </div>
        </div>
      </PageToolbar>
      {list.loading ? (
        <PageBody className="max-md:mt-2">
          <ClientRowsSkeleton />
        </PageBody>
      ) : list.error ? (
        <PageState>
          <ErrorState
            title={t("Couldn’t load your clients")}
            onRetry={() => list.reload()}
          />
        </PageState>
      ) : list.items.length === 0 ? (
        <PageState>
          {list.searching ? (
            <EmptyState
              context="explore"
              title={t("No clients found")}
              line={t("No client matches that search.")}
              ctaLabel={t("Clear Search")}
              onCta={() => list.setQuery("")}
            />
          ) : (
            <EmptyState
              context="profile"
              icon={UserRound}
              title={t("No clients yet")}
              line={t(
                "Add the people you sew for, with their phone and measurements.",
              )}
              ctaLabel={t("Add Client")}
              onCta={() => setAdding(true)}
            />
          )}
        </PageState>
      ) : (
        <PageBody className="max-md:mt-2">
          <ul
            data-testid="client-list"
            aria-busy={list.refreshing || undefined}
            className={
              list.refreshing ? "opacity-60 transition-opacity" : undefined
            }
          >
            {list.items.map((client) => (
              <li key={client.id}>
                <ClientRow client={client} />
              </li>
            ))}
          </ul>
          {list.loadingMore ? <ClientRowsSkeleton count={3} next /> : null}
          {list.hasMore && !list.loadingMore ? (
            <div ref={sentinel} className="flex justify-center py-4">
              <Button
                kind="secondary"
                onClick={() => list.loadMore()}
                data-testid="clients-show-more"
              >
                {list.loadMoreFailed
                  ? t("Couldn’t load more. Try Again")
                  : t("Show More")}
              </Button>
            </div>
          ) : null}
        </PageBody>
      )}
      {dialog}
    </AppPage>
  );
}
