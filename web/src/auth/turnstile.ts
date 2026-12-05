// Cloudflare Turnstile: loads its script once and types the part of its API the
// human check uses. The site key is public; the secret stays on the server.

/** The action the widget is rendered with; the API refuses a token for any other. */
export const TURNSTILE_ACTION = "email-code";

export const TURNSTILE_SCRIPT_URL =
  "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";

export interface TurnstileOptions {
  sitekey: string;
  action: string;
  theme: "light" | "dark";
  size: "flexible";
  appearance: "interaction-only";
  retry: "auto";
  "refresh-expired": "auto";
  callback: (token: string) => void;
  "expired-callback": () => void;
  "timeout-callback": () => void;
  "error-callback": () => void;
}

export interface TurnstileApi {
  render(container: HTMLElement, options: TurnstileOptions): string;
  reset(widgetId: string): void;
  remove(widgetId: string): void;
}

declare global {
  interface Window {
    turnstile?: TurnstileApi;
  }
}

let loading: Promise<TurnstileApi> | null = null;

/** Resolves the Turnstile API, loading its script the first time; rejects when it cannot load. */
export function loadTurnstile(): Promise<TurnstileApi> {
  if (typeof window === "undefined") {
    return Promise.reject(new Error("Turnstile needs a browser."));
  }
  if (window.turnstile) return Promise.resolve(window.turnstile);
  if (loading) return loading;
  loading = new Promise<TurnstileApi>((resolve, reject) => {
    const script = document.createElement("script");
    script.src = TURNSTILE_SCRIPT_URL;
    script.async = true;
    script.onload = () =>
      window.turnstile
        ? resolve(window.turnstile)
        : reject(new Error("Turnstile did not start."));
    script.onerror = () => reject(new Error("Turnstile could not load."));
    document.head.appendChild(script);
  }).catch((error: unknown) => {
    loading = null; // a later attempt may load it
    document
      .querySelectorAll(`script[src="${TURNSTILE_SCRIPT_URL}"]`)
      .forEach((node) => node.remove());
    throw error;
  });
  return loading;
}
