"use client";

// Dashboard toast host — view-layer surface for the MI-18 contract:
// optimistic-action failures re-toast with Retry; success/neutral toasts
// auto-dismiss (design.md §3 Toast). Pure UI state, so it lives with the
// views, not the controllers.
import {
  createContext,
  useCallback,
  useContext,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import { Toast, type ToastKind } from "@/components/ui/Toast";

export interface ToastInput {
  kind?: ToastKind;
  message: string;
  onRetry?: () => void;
  /** Trailing action button (Reposted → Undo). */
  action?: { label: string; onClick: () => void };
  /** Trailing link action (MI-3 "Saved to your looks" → View). */
  link?: { href: string; label: string };
}

interface ToastEntry extends ToastInput {
  id: number;
}

interface ToastContextValue {
  showToast: (input: ToastInput) => void;
}

const ToastContext = createContext<ToastContextValue | null>(null);

let toastSeq = 0;

/**
 * The toast host. The root layout mounts one for the whole app, so a toast
 * shown just before a route change (Block on a post permalink, then leave)
 * outlives the page that showed it; a provider inside another one defers to
 * the outer host and adds none of its own.
 */
export function ToastProvider({ children }: { children: ReactNode }) {
  const outer = useContext(ToastContext);
  const [toasts, setToasts] = useState<ToastEntry[]>([]);

  const dismiss = useCallback((id: number) => {
    setToasts((prev) => prev.filter((t) => t.id !== id));
  }, []);

  const showToast = useCallback((input: ToastInput) => {
    const id = ++toastSeq;
    setToasts((prev) => [...prev.slice(-2), { ...input, id }]);
  }, []);

  const value = useMemo(() => ({ showToast }), [showToast]);

  if (outer) return <>{children}</>;

  return (
    <ToastContext.Provider value={value}>
      {children}
      {toasts.length > 0 ? (
        <div
          aria-live="polite"
          className="fixed inset-x-0 bottom-24 z-50 md:bottom-6 flex flex-col items-center gap-2 px-4"
        >
          {toasts.map((t) => (
            <Toast
              key={t.id}
              kind={t.kind}
              message={t.message}
              link={t.link}
              action={
                t.action
                  ? {
                      label: t.action.label,
                      onClick: () => {
                        dismiss(t.id);
                        t.action?.onClick();
                      },
                    }
                  : undefined
              }
              onRetry={
                t.onRetry
                  ? () => {
                      dismiss(t.id);
                      t.onRetry?.();
                    }
                  : undefined
              }
              onDismiss={() => dismiss(t.id)}
            />
          ))}
        </div>
      ) : null}
    </ToastContext.Provider>
  );
}

/** The toasts where a provider is mounted, else null. */
export function useOptionalToasts(): ToastContextValue | null {
  return useContext(ToastContext);
}

export function useToasts(): ToastContextValue {
  const ctx = useContext(ToastContext);
  if (!ctx) throw new Error("useToasts must be used within <ToastProvider>");
  return ctx;
}
