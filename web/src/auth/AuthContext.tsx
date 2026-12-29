"use client";

// Auth controller — owns auth state; views render from it (MVC rule).
// Provider selection: TEST_MODE → TestModeAuthProvider; otherwise the
// SsoAuthProvider (Google, Apple or an emailed code, through the API's own flows).
import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import { env } from "@/config/env";
import type { Account } from "@/models";
import { moveComposerDraft } from "@/lib/composer-draft";
import { clearMeasureDrafts } from "@/lib/measure-draft";
import { recordConsentOnce, withConsent } from "@/models/repositories/consent";
import type {
  AuthProviderAdapter,
  EmailCodeRequestResult,
  HumanProof,
  SignInResult,
} from "./types";
import { TestModeAuthProvider } from "./test-mode-provider";
import { SsoAuthProvider } from "./sso-provider";
import { N_ } from "@/i18n/marker";

export type AuthStatus = "loading" | "signed_out" | "signed_in";

interface AuthContextValue {
  status: AuthStatus;
  account: Account | null;
  providerName: AuthProviderAdapter["name"];
  signInWithGoogle: () => Promise<SignInResult>;
  signInWithApple: () => Promise<SignInResult>;
  requestEmailCode: (
    email: string,
    proof?: HumanProof,
  ) => Promise<EmailCodeRequestResult>;
  verifyEmailCode: (email: string, code: string) => Promise<SignInResult>;
  requestPhoneCode: (
    phone: string,
    proof?: HumanProof,
  ) => Promise<EmailCodeRequestResult>;
  verifyPhoneCode: (phone: string, code: string) => Promise<SignInResult>;
  /** Finish a redirect sign-in with the token from the handoff exchange. */
  completeSignIn: (token: string) => Promise<SignInResult>;
  signOut: () => Promise<void>;
  /** Re-resolve /me — e.g. after designer onboarding flips account state. */
  refreshAccount: () => Promise<void>;
  /** Take a newer copy of the signed-in account, such as a Settings save returns. */
  replaceAccount: (next: Account) => void;
}

const AuthContext = createContext<AuthContextValue | null>(null);

function createProvider(): AuthProviderAdapter {
  return env.testMode ? new TestModeAuthProvider() : new SsoAuthProvider();
}

export function AuthProvider({ children }: { children: ReactNode }) {
  // Lazy state init keeps the provider instance stable across renders.
  const [provider] = useState<AuthProviderAdapter>(createProvider);

  const [status, setStatus] = useState<AuthStatus>("loading");
  const [account, setAccount] = useState<Account | null>(null);

  useEffect(() => {
    let cancelled = false;
    provider
      .restore()
      .then((session) => {
        if (cancelled) return;
        if (session) {
          setAccount(session.account);
          setStatus("signed_in");
        } else {
          setStatus("signed_out");
        }
      })
      .catch(() => {
        // flows/auth.md §2: a failed restore reads as SIGNED OUT — never an
        // error interstitial, never a stranded aria-busy gate. Providers
        // contract to resolve null (types.ts), so this is the second net
        // (mirrors mobile's boot gate).
        if (!cancelled) setStatus("signed_out");
      });
    return () => {
      cancelled = true;
    };
  }, [provider]);

  // C116: the sign-in line is consent; an account without a record gets one.
  useEffect(() => {
    if (!account) return;
    let cancelled = false;
    void recordConsentOnce(account).then((records) => {
      if (cancelled || records.length === 0) return;
      setAccount((current) =>
        current?.id === account.id ? withConsent(current, records) : current,
      );
    });
    return () => {
      cancelled = true;
    };
  }, [account]);

  const signInWithGoogle = useCallback(async (): Promise<SignInResult> => {
    const result = await provider.signInWithGoogle();
    if (result.ok) {
      setAccount(result.session.account);
      setStatus("signed_in");
    }
    return result;
  }, [provider]);

  const signInWithApple = useCallback(async (): Promise<SignInResult> => {
    const result = await provider.signInWithApple();
    if (result.ok) {
      setAccount(result.session.account);
      setStatus("signed_in");
    }
    return result;
  }, [provider]);

  const requestEmailCode = useCallback(
    (email: string, proof?: HumanProof) =>
      provider.requestEmailCode(email, proof),
    [provider],
  );

  const verifyEmailCode = useCallback(
    async (email: string, code: string): Promise<SignInResult> => {
      const result = await provider.verifyEmailCode(email, code);
      if (result.ok) {
        setAccount(result.session.account);
        setStatus("signed_in");
      }
      return result;
    },
    [provider],
  );

  const requestPhoneCode = useCallback(
    (phone: string, proof?: HumanProof) =>
      provider.requestPhoneCode(phone, proof),
    [provider],
  );

  const verifyPhoneCode = useCallback(
    async (phone: string, code: string): Promise<SignInResult> => {
      const result = await provider.verifyPhoneCode(phone, code);
      if (result.ok) {
        setAccount(result.session.account);
        setStatus("signed_in");
      }
      return result;
    },
    [provider],
  );

  const completeSignIn = useCallback(
    async (token: string): Promise<SignInResult> => {
      if (!provider.completeSignIn) {
        return {
          ok: false,
          code: "sso_unavailable",
          message: N_("Sign-in cannot be completed here."),
        };
      }
      const result = await provider.completeSignIn(token);
      if (result.ok) {
        setAccount(result.session.account);
        setStatus("signed_in");
      }
      return result;
    },
    [provider],
  );

  const signOut = useCallback(async () => {
    clearMeasureDrafts();
    await provider.signOut();
    setAccount(null);
    setStatus("signed_out");
  }, [provider]);

  const refreshAccount = useCallback(async () => {
    const session = await provider.restore();
    if (session) setAccount(session.account);
  }, [provider]);

  const replaceAccount = useCallback((next: Account) => {
    setAccount((current) => {
      if (current === null || current.id !== next.id) return current;
      // Idempotent, so StrictMode's second run of this updater is harmless.
      if (current.username !== next.username) {
        moveComposerDraft(current.username, next.username);
      }
      return next;
    });
  }, []);

  const value = useMemo(
    () => ({
      status,
      account,
      providerName: provider.name,
      signInWithGoogle,
      signInWithApple,
      requestEmailCode,
      verifyEmailCode,
      requestPhoneCode,
      verifyPhoneCode,
      completeSignIn,
      signOut,
      refreshAccount,
      replaceAccount,
    }),
    [
      status,
      account,
      provider.name,
      signInWithGoogle,
      signInWithApple,
      requestEmailCode,
      verifyEmailCode,
      requestPhoneCode,
      verifyPhoneCode,
      completeSignIn,
      signOut,
      refreshAccount,
      replaceAccount,
    ],
  );

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

/** The session status for a public page: signed out where no provider wraps it (a test, a story). */
export function useAuthStatus(): AuthStatus {
  return useContext(AuthContext)?.status ?? "signed_out";
}

export function useAuth(): AuthContextValue {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error("useAuth must be used within <AuthProvider>");
  return ctx;
}
