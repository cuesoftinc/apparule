// Auth provider abstraction (web-standard TEST_MODE rule): the app talks to
// this interface only: TestModeAuthProvider under TEST_MODE,
// SsoAuthProvider against the real backend. Sign-in is Google, Apple or an
// emailed one-time code (flows/auth.md); never a password.
import type { Account } from "@/models";

export interface AuthSession {
  account: Account;
}

export type SignInResult =
  | { ok: true; session: AuthSession }
  | {
      ok: false;
      /** snake_case, mirrors the error-code style of the API taxonomy. */
      code:
        | "sso_unavailable"
        | "redirecting"
        | "network_failed"
        | "code_invalid"
        | "account_disabled"
        | "rate_limited";
      message: string;
    };

/** The proof a code request carries that the caller is a person (web: a Turnstile token). */
export interface HumanProof {
  platform: "web";
  token: string;
}

export type EmailCodeRequestResult =
  | {
      ok: true;
      /** Seconds the code stays valid. */
      expiresIn: number;
      /** Seconds before another code can be requested. */
      resendAfter: number;
    }
  | {
      ok: false;
      code:
        | "invalid_email"
        | "rate_limited"
        | "human_proof_required"
        | "human_proof_unavailable"
        | "network_failed";
      message: string;
    };

export interface AuthProviderAdapter {
  readonly name: "test-mode" | "sso";
  signInWithGoogle(): Promise<SignInResult>;
  /** Hands the browser to the API's Apple flow, like Google. */
  signInWithApple(): Promise<SignInResult>;
  /** Emails a six-digit code; the answer is the same for any address. */
  requestEmailCode(
    email: string,
    proof?: HumanProof,
  ): Promise<EmailCodeRequestResult>;
  /** Texts a six-digit code to a number with its country code. */
  requestPhoneCode(
    phone: string,
    proof?: HumanProof,
  ): Promise<EmailCodeRequestResult>;
  /** Redeems the texted code for a session. */
  verifyPhoneCode(phone: string, code: string): Promise<SignInResult>;
  /** Redeems the emailed code for a session. */
  verifyEmailCode(email: string, code: string): Promise<SignInResult>;
  /** Finish a redirect sign-in with the bearer from the handoff exchange. */
  completeSignIn?(token: string): Promise<SignInResult>;
  signOut(): Promise<void>;
  /**
   * Restore an existing session on app load (session cookie).
   * Contract (flows/auth.md §2, ratified 2026-07-22): implementations
   * resolve `null` on any failure and MUST NOT reject — a failed restore
   * reads as signed out. AuthContext still catches as a second net.
   */
  restore(): Promise<AuthSession | null>;
}
